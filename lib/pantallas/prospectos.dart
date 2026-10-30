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
    return Scaffold(
      backgroundColor: prSuelo,
      appBar: AppBar(
        backgroundColor: prSuelo,
        surfaceTintColor: Colors.transparent,
        titleSpacing: _tab == 0 && e.iniciado ? 4 : null,
        // En la pestaña de prospectos, el título es Revisar | Lista: la de abajo ya dice dónde se está.
        title: _tab == 0 && e.iniciado ? _Segmento(valor: e.vista, alCambiar: e.cambiarVista) : Text(_titulos[_tab]),
      ),
      body: Stack(
        children: [
          Positioned.fill(child: cuerpo),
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
  const _Segmento({required this.valor, required this.alCambiar});

  final String valor;
  final void Function(String) alCambiar;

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
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: si ? prPapel : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
              boxShadow: si && !pal.nocturno ? const [BoxShadow(color: Color(0x1F0F172A), blurRadius: 3, offset: Offset(0, 1))] : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icono, size: 18, color: si ? prTinta : prGris),
                const SizedBox(width: 6),
                Text(texto, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: si ? prTinta : prGris)),
              ],
            ),
          ),
        ),
      );
    }

    return Align(
      alignment: Alignment.centerLeft,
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
  const _PastillaSelector({required this.e, required this.clave, required this.numero, required this.alTocar});

  final ProspectosEstado e;
  final String clave;
  final int numero;
  final VoidCallback alTocar;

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
                  const SizedBox(width: 8),
                  Text('$numero', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: tono, fontFeatures: prTabular)),
                  Icon(Icons.expand_more, color: tono),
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

class _Revisar extends StatefulWidget {
  const _Revisar({required this.e, required this.alAbrirFicha});

  final ProspectosEstado e;
  final Future<void> Function(int id) alAbrirFicha;

  @override
  State<_Revisar> createState() => _RevisarState();
}

class _RevisarState extends State<_Revisar> with SingleTickerProviderStateMixin {
  late PageController _paginas = PageController(viewportFraction: 0.92, initialPage: widget.e.colaRevisar.idx);
  late final AnimationController _sello;
  String _de = '';
  DateTime? _avisoPrimero;

  /// La tarjeta que se está sellando: su id, a dónde va y hacia qué lado sale.
  ({int id, String hacia, bool izquierda})? _sellando;

  ProspectosEstado get e => widget.e;

  @override
  void initState() {
    super.initState();
    _sello = AnimationController(vsync: this, duration: const Duration(milliseconds: 520));
    _de = e.estadoRevisar;
  }

  /// En la primera, deslizar a la derecha no tiene adónde volver: se dice (como la web), una vez cada tanto.
  bool _alDesbordar(OverscrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.horizontal || n.overscroll >= 0 || e.colaRevisar.idx != 0) return false;
    final ahora = DateTime.now();
    if (_avisoPrimero == null || ahora.difference(_avisoPrimero!) > const Duration(seconds: 2)) {
      _avisoPrimero = ahora;
      avisoSobreLaBarra(context, 'Este es el primero.', margenAbajo: 80);
    }
    return false;
  }

  @override
  void dispose() {
    _paginas.dispose();
    _sello.dispose();
    super.dispose();
  }

  Map<String, dynamic>? get _actual {
    final c = e.colaRevisar;
    return c.idx >= 0 && c.idx < c.filas.length ? c.filas[c.idx] : null;
  }

  /// La página del control y la tarjeta de la cola, de acuerdo (al volver con «Deshacer» o al cambiar de estado).
  void _alinear() {
    final c = e.colaRevisar;
    if (_de != c.estado) {
      _de = c.estado;
      final viejo = _paginas;
      _paginas = PageController(viewportFraction: 0.92, initialPage: c.idx);
      WidgetsBinding.instance.addPostFrameCallback((_) => viejo.dispose());
      return;
    }
    if (_paginas.hasClients && (_paginas.page ?? 0).round() != c.idx) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _paginas.hasClients && (_paginas.page ?? 0).round() != e.colaRevisar.idx) _paginas.jumpToPage(e.colaRevisar.idx);
      });
    }
  }

  void _alPasar(int i) {
    final c = e.colaRevisar;
    c.idx = i;
    if (c.hayMas && i >= c.filas.length - 3) e.cargar(c, mas: true);
    if (i < c.filas.length) e.adelantarFicha(aInt(c.filas[i]['id']));
    if (i + 1 < c.filas.length) e.adelantarFicha(aInt(c.filas[i + 1]['id']));
    setState(() {});
  }

  Future<void> _elegirEstado() async {
    final r = await _hojaEstados(context, e, actual: e.estadoRevisar, conteos: e.conteos);
    if (r != null && r.isNotEmpty) e.revisarEstado(r);
  }

  Future<void> _decidir(Map<String, dynamic> f, String hacia, {String tipo = 'estado'}) async {
    if (_sellando != null) return;
    final id = aInt(f['id']);
    var obs = '';
    if (hacia == 'no_calificado') {
      final m = await pedirMotivoNoCalifica(context, e);
      if (m == null || !mounted) return;
      obs = m;
    }
    HapticFeedback.lightImpact();
    final reducir = MediaQuery.disableAnimationsOf(context);
    setState(() => _sellando = (id: id, hacia: hacia, izquierda: hacia == 'no_calificado'));
    _sello.duration = Duration(milliseconds: reducir ? 160 : 520);
    await _sello.forward(from: 0);
    if (!mounted) return;
    e.decidir(id, hacia, tipo: tipo, obs: obs);
    _sello.value = 0;
    setState(() => _sellando = null);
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

  @override
  Widget build(BuildContext context) {
    _alinear();
    final c = e.colaRevisar;
    final actual = _actual;
    if (actual != null) e.adelantarFicha(aInt(actual['id']));
    final ficha = actual == null ? null : e.fichas[aInt(actual['id'])];
    final numero = c.cargada ? c.total : (e.conteos[c.estado] ?? 0);
    final hayTarjetas = c.filas.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Row(
            children: [
              Flexible(child: _PastillaSelector(e: e, clave: c.estado, numero: numero, alTocar: _elegirEstado)),
              const SizedBox(width: 10),
              if (hayTarjetas && c.idx < c.filas.length)
                Text('${c.idx + 1} de $numero', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: prGris, fontFeatures: prTabular)),
            ],
          ),
        ),
        Expanded(
          child: !c.cargada && c.cargando
              ? const CargandoFicha()
              : (!c.cargada && c.error != null)
                  ? CargandoFicha(error: c.error, alReintentar: () => e.cargar(c))
                  : NotificationListener<OverscrollNotification>(
                      onNotification: _alDesbordar,
                      child: PageView.builder(
                      key: ValueKey('pila_${c.estado}'),
                      controller: _paginas,
                      // Como la web (5ecbe672, Marcos): deslizar a la IZQUIERDA pasa al siguiente y a la DERECHA vuelve
                      // al anterior. Nunca decide.
                      onPageChanged: _alPasar,
                      itemCount: c.filas.length + 1,
                      itemBuilder: (_, i) {
                        if (i >= c.filas.length) return _Fin(e: e, c: c, alElegir: _elegirEstado);
                        final f = c.filas[i];
                        final tarjeta = _Tarjeta(e: e, f: f, alVerFicha: () => widget.alAbrirFicha(aInt(f['id'])));
                        final s = _sellando;
                        if (s == null || s.id != aInt(f['id'])) return tarjeta;
                        return _Sellada(animacion: _sello, estado: e.estado(s.hacia), izquierda: s.izquierda, reducir: MediaQuery.disableAnimationsOf(context), child: tarjeta);
                      },
                    ),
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
                        ocupada: _sellando != null,
                        alDecidir: (h) => _decidir(actual, h),
                        alMas: () => _mas(actual),
                        alVerFicha: () => widget.alAbrirFicha(aInt(actual['id'])),
                      )),
          ),
        ),
      ],
    );
  }
}

/// La tarjeta del candidato: lo que hace falta para decidir (foto, cargo, de dónde es, formulario, prueba y cita).
class _Tarjeta extends StatelessWidget {
  const _Tarjeta({required this.e, required this.f, required this.alVerFicha});

  final ProspectosEstado e;
  final Map<String, dynamic> f;
  final VoidCallback alVerFicha;

  @override
  Widget build(BuildContext context) {
    final est = e.estado(aTexto(f['estado']));
    final datos = <String>[
      if (aInt(f['edad']) > 0) '${aInt(f['edad'])} años',
      if (aTexto(f['lugar']).isNotEmpty) aTexto(f['lugar']),
    ];
    final etiquetas = etiquetasDeFila(f);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: Container(
        decoration: BoxDecoration(color: prPapel, borderRadius: BorderRadius.circular(28), boxShadow: prSombra, border: pal.nocturno ? Border.all(color: prLinea) : null),
        clipBehavior: Clip.antiAlias,
        child: LayoutBuilder(
          builder: (context, caja) {
            final lado = math.min(150.0, math.max(96.0, caja.maxHeight * 0.3));
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 22, 20, 16),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: math.max(0.0, caja.maxHeight - 38)),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    FotoProspecto(api: e.api, url: aTexto(f['foto']), iniciales: aTexto(f['iniciales']), lado: lado, color: est?.color),
                    const SizedBox(height: 14),
                    Text(aTexto(f['nombre']),
                        textAlign: TextAlign.center, style: TextStyle(fontSize: 22, height: 1.15, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: prTinta)),
                    if (aTexto(f['cargo']).isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(aTexto(f['cargo']), textAlign: TextAlign.center, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: prTinta2)),
                    ],
                    if (datos.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(datos.join(' · '), textAlign: TextAlign.center, style: TextStyle(fontSize: 14.5, color: prGris)),
                    ],
                    if (aTexto(f['hace']).isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text('Se postuló ${aTexto(f['hace'])}', style: TextStyle(fontSize: 14, color: prGris)),
                      ),
                    if (etiquetas.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Wrap(alignment: WrapAlignment.center, spacing: 6, runSpacing: 6, children: etiquetas),
                    ],
                    const SizedBox(height: 16),
                    TextButton.icon(
                      key: ValueKey('ver_ficha_${aInt(f['id'])}'),
                      onPressed: alVerFicha,
                      style: TextButton.styleFrom(foregroundColor: prAzul, minimumSize: const Size(0, 44)),
                      icon: const Icon(Icons.badge_outlined, size: 20),
                      label: const Text('Ver ficha completa', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// El sello: la tarjeta se tiñe con el color del estado nuevo, recibe su nombre y sale (avanzar arriba a la derecha,
/// «No califica» a la izquierda). Con movimiento reducido, solo se funde.
class _Sellada extends StatelessWidget {
  const _Sellada({required this.animacion, required this.estado, required this.izquierda, required this.reducir, required this.child});

  final Animation<double> animacion;
  final EstadoProspecto? estado;
  final bool izquierda;
  final bool reducir;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tono = estado?.tono ?? const Color(0xFF1D4ED8);
    return AnimatedBuilder(
      animation: animacion,
      child: child,
      builder: (context, hijo) {
        final t = animacion.value;
        if (reducir) return Opacity(opacity: 1 - t, child: hijo);
        // 0–0,4: el tinte y el sello; 0,4–1: sale.
        final sello = Curves.easeOutCubic.transform((t / 0.4).clamp(0.0, 1.0));
        final sale = Curves.easeInCubic.transform(((t - 0.4) / 0.6).clamp(0.0, 1.0));
        final ancho = MediaQuery.sizeOf(context).width;
        final dx = (izquierda ? -1 : 1) * sale * ancho * 1.1;
        final dy = izquierda ? sale * 40 : -sale * 120;
        return Opacity(
          opacity: 1 - sale * 0.6,
          child: Transform.translate(
            offset: Offset(dx, dy),
            child: Transform.rotate(
              angle: (izquierda ? -1 : 1) * sale * 0.18,
              child: Stack(
                children: [
                  hijo!,
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: DecoratedBox(
                          decoration: BoxDecoration(color: tono.withValues(alpha: 0.16 * sello), borderRadius: BorderRadius.circular(28)),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 34,
                    left: 0,
                    right: 0,
                    child: IgnorePointer(
                      child: Center(
                        child: Opacity(
                          opacity: sello,
                          child: Transform.scale(
                            scale: 1.25 - 0.25 * sello,
                            child: Transform.rotate(
                              angle: izquierda ? 0.14 : -0.14,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                                decoration: BoxDecoration(
                                  color: prPapel.withValues(alpha: 0.9),
                                  border: Border.all(color: tono, width: 3),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text((estado?.label ?? '').toUpperCase(),
                                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, letterSpacing: 1.2, color: tono)),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Lo que queda al final de la pila: la siguiente tanda en camino, o que ya no hay más en este estado.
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
    return Padding(
      padding: const EdgeInsets.all(4),
      child: Container(
        decoration: BoxDecoration(color: prPapel, borderRadius: BorderRadius.circular(28), border: Border.all(color: prLinea)),
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(vacia ? Icons.inbox_outlined : Icons.task_alt, size: 56, color: est?.color ?? prGris),
            const SizedBox(height: 14),
            Text(vacia ? 'No hay ${(est?.plural ?? 'prospectos').toLowerCase()}' : 'Revisaste todos los ${(est?.plural ?? '').toLowerCase()}',
                textAlign: TextAlign.center, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: prTinta)),
            const SizedBox(height: 6),
            Text('Elige otro estado para seguir revisando.', textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: prGris)),
            const SizedBox(height: 16),
            OutlinedButton.icon(onPressed: alElegir, icon: const Icon(Icons.swap_horiz), label: const Text('Ver otro estado')),
          ],
        ),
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
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 28),
        children: [
          if (grupos.isEmpty) Padding(padding: const EdgeInsets.all(32), child: Text('No hay formularios activos.', textAlign: TextAlign.center, style: TextStyle(color: prGris))),
          for (final g in grupos) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
              child: Text(aTexto(g['titulo']), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: prTinta)),
            ),
            ..._tarjetas(aListaDeMapas(g['items'])),
          ],
        ],
      ),
    );
  }

  /// Los de un cargo van juntos, en una tarjeta con su buscador (Marcos, 30 oct 2026); los demás, uno por tarjeta.
  List<Widget> _tarjetas(List<Map<String, dynamic>> items) {
    final out = <Widget>[];
    final porCargo = <String, List<Map<String, dynamic>>>{};
    for (final it in items) {
      final tipo = aTexto(it['tipo']);
      if (tipo == 'postulacion_cargo' || tipo == 'propuesta_cargo') {
        final lista = porCargo.putIfAbsent(tipo, () => <Map<String, dynamic>>[]);
        if (lista.isEmpty) out.add(_PorCargo(tipo: tipo, items: lista));
        lista.add(it);
      } else {
        out.add(_FormularioTarjeta(it: it));
      }
    }
    return out;
  }
}

/// Mandar un formulario: por WhatsApp (sin número: WhatsApp pide a quién), copiar el enlace o compartirlo.
Future<void> _mandarFormulario(BuildContext context, Map<String, dynamic> it, String via) async {
  final texto = aTexto(it['texto']);
  final url = aTexto(it['url']);
  if (via == 'whatsapp') return abrirEnlace(context, aTexto(it['whatsapp']));
  if (via == 'copiar') {
    final mensajero = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: url));
    mensajero.showSnackBar(const SnackBar(content: Text('Enlace copiado.')));
    return;
  }
  await SharePlus.instance.share(ShareParams(text: texto.isEmpty ? url : texto, subject: aTexto(it['titulo'])));
}

class _BotonesFormulario extends StatelessWidget {
  const _BotonesFormulario({required this.it});

  final Map<String, dynamic> it;

  @override
  Widget build(BuildContext context) {
    ButtonStyle borde() => OutlinedButton.styleFrom(
          foregroundColor: prTinta,
          minimumSize: const Size(0, 44),
          side: BorderSide(color: prLinea, width: 1.5),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        );
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        FilledButton.icon(
          onPressed: () => _mandarFormulario(context, it, 'whatsapp'),
          style: FilledButton.styleFrom(backgroundColor: prWa, foregroundColor: Colors.white, minimumSize: const Size(0, 44), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
          icon: const Icon(Icons.chat_outlined, size: 18),
          label: const Text('WhatsApp', style: TextStyle(fontWeight: FontWeight.w700)),
        ),
        OutlinedButton.icon(onPressed: () => _mandarFormulario(context, it, 'copiar'), style: borde(), icon: const Icon(Icons.link, size: 18), label: const Text('Copiar enlace')),
        OutlinedButton.icon(onPressed: () => _mandarFormulario(context, it, 'compartir'), style: borde(), icon: const Icon(Icons.share_outlined, size: 18), label: const Text('Compartir')),
      ],
    );
  }
}

class _FormularioTarjeta extends StatelessWidget {
  const _FormularioTarjeta({required this.it});

  final Map<String, dynamic> it;

  @override
  Widget build(BuildContext context) {
    final desc = aTexto(it['descripcion']);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: prPapel, borderRadius: BorderRadius.circular(20), boxShadow: prSombra),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(aTexto(it['titulo']), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: prTinta)),
          if (desc.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(desc, style: TextStyle(fontSize: 14, height: 1.4, color: prGris))),
          const SizedBox(height: 10),
          _BotonesFormulario(it: it),
        ],
      ),
    );
  }
}

/// Los formularios de un cargo (postularse a él, o su propuesta) en UNA tarjeta, con buscador: tocar un cargo abre cómo
/// mandarlo.
class _PorCargo extends StatefulWidget {
  const _PorCargo({required this.tipo, required this.items});

  final String tipo;
  final List<Map<String, dynamic>> items;

  @override
  State<_PorCargo> createState() => _PorCargoState();
}

class _PorCargoState extends State<_PorCargo> {
  final _buscar = TextEditingController();

  @override
  void dispose() {
    _buscar.dispose();
    super.dispose();
  }

  Future<void> _abrir(Map<String, dynamic> it) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: prPapel,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(aTexto(it['titulo']), style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: prTinta)),
              if (aTexto(it['descripcion']).isNotEmpty)
                Padding(padding: const EdgeInsets.only(top: 4), child: Text(aTexto(it['descripcion']), style: TextStyle(fontSize: 14, color: prGris))),
              const SizedBox(height: 14),
              _BotonesFormulario(it: it),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final propuesta = widget.tipo == 'propuesta_cargo';
    final q = _buscar.text.trim().toLowerCase();
    final vistos = widget.items.where((it) => q.isEmpty || aTexto(it['cargo']).toLowerCase().contains(q) || aTexto(it['titulo']).toLowerCase().contains(q)).toList();
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
      decoration: BoxDecoration(color: prPapel, borderRadius: BorderRadius.circular(20), boxShadow: prSombra),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(propuesta ? 'Propuesta de un cargo' : 'Postularse a un cargo', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: prTinta)),
          Padding(
            padding: const EdgeInsets.only(top: 3, bottom: 10),
            child: Text(
              propuesta ? 'Las preguntas del cargo para quien ya se postuló (${widget.items.length}).' : 'La postulación con el cargo ya elegido (${widget.items.length}).',
              style: TextStyle(fontSize: 14, height: 1.4, color: prGris),
            ),
          ),
          if (widget.items.length > 4)
            TextField(
              controller: _buscar,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: 'Buscar el cargo',
                isDense: true,
                filled: true,
                fillColor: prHueco,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
              ),
            ),
          for (final it in vistos.take(q.isEmpty ? 8 : 40))
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(aTexto(it['cargo']).isEmpty ? aTexto(it['titulo']) : aTexto(it['cargo']), style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: prTinta)),
              trailing: Icon(Icons.send_outlined, color: prGris),
              onTap: () => _abrir(it),
            ),
          if (q.isEmpty && vistos.length > 8)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text('Y ${vistos.length - 8} más: búscalo por su nombre.', style: TextStyle(fontSize: 13.5, color: prGris)),
            ),
          if (vistos.isEmpty) Padding(padding: const EdgeInsets.all(12), child: Text('Ningún cargo con ese nombre.', style: TextStyle(color: prGris))),
        ],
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
