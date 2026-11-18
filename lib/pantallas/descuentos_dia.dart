import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api.dart';
import '../estado/descuentos_dia_estado.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/ficha_comun.dart';

// «Descuentos del día» del ⊞ (app 0.9.14, 31 oct 2026), como la pantalla del chat web (`chat/descuentos_dia.blade.php`):
// editar (la tasa, las cuatro tarjetas con Vendedores | Gerentes y sus − y +, lo cambiado en ámbar con su «antes», y
// las observaciones numeradas), revisar (antes → después, el aviso si una tasa se mueve más de 20 % y «Así queda hoy»)
// y listo. Guarda por los mismos métodos del modal de la cabecera.
//
// Las observaciones se ordenan como en la web (5 nov 2026): mantener presionado el TÍTULO y arrastrar, o las flechas ↑ ↓.
// El orden es el de la lista que se guarda y el del aviso; el contrato no cambia.

Color get _suelo => pal.pantalla(pal.superficie);
Color get _papel => pal.tarjeta;
Color get _hueco => pal.claro(const Color(0xFFF1F5F9));
Color get _tinta => pal.tinta;
Color get _tinta2 => pal.oscuro(const Color(0xFF334155));
Color get _gris => pal.oscuro(const Color(0xFF475569));
Color get _linea => pal.claro(const Color(0xFFE2E8F0));
Color get _acento => pal.oscuro(const Color(0xFFC2410C));
Color get _ambar => pal.oscuro(const Color(0xFFB45309));
Color get _ambarVelo => pal.claro(const Color(0xFFFEF3C7));
Color get _rojo => pal.oscuro(const Color(0xFFB91C1C));
Color get _verde => pal.oscuro(const Color(0xFF15803D));
Color get _verdeVelo => pal.claro(const Color(0xFFDCFCE7));
Color get _azul => pal.oscuro(const Color(0xFF1D4ED8));
Color get _azulVelo => pal.claro(const Color(0xFFDBEAFE));

const _tabular = [FontFeature.tabularFigures()];

/// Abre la herramienta. Devuelve el aviso para el chat, o null si se cerró sin guardar.
Future<String?> abrirDescuentosDia(BuildContext context, {required Api api}) =>
    Navigator.of(context).push<String>(MaterialPageRoute<String>(builder: (_) => DescuentosDiaPantalla(estado: DescuentosDiaEstado(api))));

/// Una observación en pantalla. El texto y la llave son de la tarjeta y no del lugar: al moverla, lo escrito se va con ella.
class _TarjetaObs {
  _TarjetaObs(this.id);

  /// Fijo mientras viva la tarjeta; lo que cambia es su lugar en `_obs`.
  final int id;
  final texto = TextEditingController();

  /// Lleva la tarjeta de un lugar a otro sin rehacer su `TextField`: el que escribe no pierde el foco ni el cursor.
  final llave = GlobalKey();
}

class DescuentosDiaPantalla extends StatefulWidget {
  const DescuentosDiaPantalla({super.key, required this.estado});

  final DescuentosDiaEstado estado;

  @override
  State<DescuentosDiaPantalla> createState() => _DescuentosDiaPantallaState();
}

class _DescuentosDiaPantallaState extends State<DescuentosDiaPantalla> {
  // El estado se guarda UNA vez: el `builder` de la ruta vuelve a correr cuando se reconstruye el Navigator (al
  // cambiar la apariencia, p. ej. el modo noche automático) y trae un estado nuevo, sin abrir (18 nov 2026).
  late final DescuentosDiaEstado _e = widget.estado;
  final _controles = <String, TextEditingController>{};
  final _obs = <_TarjetaObs>[];
  var _idObs = 0;
  final _scroll = ScrollController();
  bool _guardado = false;

  @override
  void initState() {
    super.initState();
    _e.addListener(_alCambiar);
    _e.abrir().then((_) => _sincronizar());
  }

  @override
  void dispose() {
    _e.removeListener(_alCambiar);
    for (final c in _controles.values) {
      c.dispose();
    }
    for (final o in _obs) {
      o.texto.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  /// Las casillas con lo que tiene el estado (al abrir y al volver a editar).
  void _sincronizar() {
    for (final g in const ['v', 'g', 't']) {
      final llaves = g == 't' ? const ['bcv', 'usdt'] : _e.filas.keys;
      for (final k in llaves) {
        _control(g, k).text = _e.valor(g, k);
      }
    }
    while (_obs.length < _e.observaciones.length) {
      _obs.add(_TarjetaObs(_idObs++));
    }
    while (_obs.length > _e.observaciones.length) {
      _soltarObs(_obs.removeLast());
    }
    for (var i = 0; i < _obs.length; i++) {
      if (_obs[i].texto.text != _e.observaciones[i]) _obs[i].texto.text = _e.observaciones[i];
    }
    if (mounted) setState(() {});
  }

  /// El `TextField` de la tarjeta sigue montado hasta el próximo cuadro: su control se libera después.
  void _soltarObs(_TarjetaObs o) => WidgetsBinding.instance.addPostFrameCallback((_) => o.texto.dispose());

  /// Lo que se teclea va al lugar que la tarjeta tenga ahora, no al que tenía cuando se pintó.
  void _escribirObs(_TarjetaObs o, String v) {
    final i = _obs.indexOf(o);
    if (i >= 0 && i < _e.observaciones.length) _e.observaciones[i] = v;
  }

  /// `_obs` y las observaciones del estado se mueven a la par: las dos listas van lugar por lugar.
  void _moverObs(int de, int a) {
    final o = _obs.removeAt(de);
    _obs.insert(a, o);
    _e.moverObservacion(de, a);
    HapticFeedback.selectionClick();
    // Como `scrollIntoView` de la web: si la tarjeta se salió de la pantalla, la pantalla va tras ella.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = o.llave.currentContext;
      if (c == null || !c.mounted) return;
      Scrollable.ensureVisible(
        c,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        alignmentPolicy: a < de ? ScrollPositionAlignmentPolicy.keepVisibleAtStart : ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      );
    });
  }

  void _quitarObs(int i) {
    // Se va la tarjeta de ese lugar, no la última; si es la única que queda, solo se vacía.
    if (_obs.length > 1) _soltarObs(_obs.removeAt(i));
    _e.quitarObservacion(i);
    _sincronizar();
  }

  TextEditingController _control(String g, String k) => _controles.putIfAbsent('$g:$k', () => TextEditingController(text: _e.valor(g, k)));

  void _aviso(String t, {bool mal = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(t), behavior: SnackBarBehavior.floating, backgroundColor: mal ? const Color(0xFF991B1B) : null));
  }

  Future<void> _siguiente() async {
    FocusScope.of(context).unfocus();
    if (_e.fase == 'editar') {
      final mal = _e.revisar();
      if (mal != null) {
        HapticFeedback.mediumImpact();
        final p = mal.split(':');
        _aviso(_e.errorDe(p[0], p[1]) ?? 'Revisa el valor marcado en rojo.', mal: true);
        return;
      }
      if (_scroll.hasClients) _scroll.jumpTo(0);
      return;
    }
    if (_e.fase == 'revisar') {
      final error = await _e.guardar();
      if (!mounted) return;
      if (error != null) {
        HapticFeedback.mediumImpact();
        _aviso(error, mal: true);
      } else {
        HapticFeedback.lightImpact();
        _guardado = true;
      }
    }
  }

  bool _atras() {
    if (_e.fase == 'revisar') {
      _e.volverAEditar();
      return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final d = _e.datos;
    final ultimo = _e.ultimo;
    String sub = '';
    if (_e.fase == 'editar' && ultimo != null) {
      final cuando = aFecha(ultimo['cuando'])?.toLocal();
      sub = 'Última vez: ${cuando == null ? '' : '${cuando.day}/${cuando.month} ${cuando.hour % 12 == 0 ? 12 : cuando.hour % 12}:${cuando.minute.toString().padLeft(2, '0')} ${cuando.hour < 12 ? 'am' : 'pm'}'}'
          '${aTexto(ultimo['por']).isEmpty ? '' : ' · ${aTexto(ultimo['por'])}'}';
    } else if (_e.fase == 'revisar') {
      sub = 'Revisa antes de guardar';
    }
    return PopScope(
      canPop: _e.fase != 'revisar',
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _atras();
      },
      child: Scaffold(
        backgroundColor: _suelo,
        appBar: AppBar(
          backgroundColor: _papel,
          surfaceTintColor: Colors.transparent,
          leading: IconButton(
            tooltip: _e.fase == 'revisar' ? 'Atrás' : 'Cerrar',
            icon: Icon(_e.fase == 'revisar' ? Icons.arrow_back_rounded : Icons.close_rounded),
            onPressed: () {
              if (_atras()) Navigator.of(context).pop(_guardado ? 'Descuentos del día guardados.' : null);
            },
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Descuentos del día', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              if (sub.isNotEmpty) Text(sub, style: TextStyle(fontSize: 12.5, color: _gris)),
            ],
          ),
        ),
        body: d == null
            ? CargandoFicha(error: _e.error, alReintentar: () => _e.abrir().then((_) => _sincronizar()))
            : CustomScrollView(
                controller: _scroll,
                slivers: switch (_e.fase) {
                  'revisar' => [_trozo(_revisar(), arriba: 12, abajo: 24)],
                  'listo' => [_trozo(_listo(), arriba: 12, abajo: 24)],
                  _ => _editar(),
                },
              ),
        bottomNavigationBar: d == null || _e.fase == 'listo' ? null : _pie(),
      ),
    );
  }

  Widget _pie() {
    final revisar = _e.fase == 'revisar';
    final hayCambios = _e.cambios.isNotEmpty;
    return Material(
      color: _papel,
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          child: SizedBox(
            height: 52,
            child: FilledButton(
              key: const ValueKey('dd_siguiente'),
              onPressed: _e.enviando ? null : _siguiente,
              style: FilledButton.styleFrom(
                backgroundColor: revisar ? _verde : _acento,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              child: _e.enviando
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                  : Text(revisar ? (hayCambios ? 'Guardar y enviar' : 'Enviar el aviso de hoy') : 'Revisar', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
          ),
        ),
      ),
    );
  }

  /// Un tramo de la pantalla: lo que antes eran los hijos del `ListView`, con su mismo margen.
  Widget _trozo(List<Widget> hijos, {double arriba = 0, double abajo = 0}) => SliverPadding(
        padding: EdgeInsets.fromLTRB(14, arriba, 14, abajo),
        sliver: SliverList(delegate: SliverChildListDelegate(hijos)),
      );

  // ── Editar ─────────────────────────────────────────────────

  Widget _seccion(String titulo, {String? nota, String? ayuda}) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(child: Text(titulo, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, letterSpacing: -0.2, color: _tinta))),
                if (nota != null) ...[const SizedBox(width: 8), Flexible(child: Text(nota, textAlign: TextAlign.right, style: TextStyle(fontSize: 12.5, color: _gris)))],
              ],
            ),
            if (ayuda != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(ayuda, style: TextStyle(fontSize: 12.5, height: 1.3, color: _gris))),
          ],
        ),
      );

  Widget _tarjeta(List<Widget> hijos) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(color: _papel, borderRadius: BorderRadius.circular(18), border: Border.all(color: _linea)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: hijos),
      );

  /// Las observaciones van en un sliver del MISMO scroll de la pantalla: en una lista con `shrinkWrap` el arrastre tendría
  /// su propio `Scrollable`, que no se mueve, y la pantalla no avanzaría sola al llegar al borde.
  List<Widget> _editar() => [
        _trozo(_datosDelDia(), arriba: 12, abajo: _e.conObservaciones ? 0 : 24),
        if (_e.conObservaciones) ...[
          _trozo([_seccion('Observaciones', ayuda: 'Salen en este orden. Mantén presionado el título para moverlas.')]),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            sliver: SliverReorderableList(
              itemCount: math.min(_e.observaciones.length, _obs.length),
              itemBuilder: _observacion,
              proxyDecorator: _alzada,
              onReorderStart: (_) {
                FocusScope.of(context).unfocus();
                HapticFeedback.mediumImpact();
              },
              // `a` cuenta con la tarjeta todavía en su sitio: bajando, queda un lugar antes.
              onReorder: (de, a) => _moverObs(de, de < a ? a - 1 : a),
            ),
          ),
          _trozo([
            OutlinedButton.icon(
              key: const ValueKey('dd_obs_mas'),
              onPressed: () {
                if (_e.observaciones.length >= _e.maxObservaciones) {
                  _aviso('Hasta ${_e.maxObservaciones} observaciones.', mal: true);
                  return;
                }
                _e.agregarObservacion();
                _sincronizar();
              },
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48), foregroundColor: _acento, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Añadir observación'),
            ),
          ], abajo: 24),
        ],
      ];

  /// La tarjeta en la mano. Se pinta en el `Overlay`, fuera del `Scaffold`: sin un `Material` aquí, el `TextField` y los
  /// botones de la tarjeta revientan. La sombra va en su propia capa porque el margen de abajo es parte de la tarjeta, y
  /// la pila se mide por la tarjeta: aquí llega con alto libre, así que `StackFit.expand` no puede.
  Widget _alzada(Widget hijo, int _, Animation<double> avance) => AnimatedBuilder(
        animation: avance,
        child: hijo,
        builder: (_, c) {
          final t = Curves.easeOut.transform(avance.value);
          return IgnorePointer(
            child: Transform.scale(
              scale: 1 + 0.02 * t,
              child: Stack(
                children: [
                  Positioned.fill(bottom: 10, child: Material(color: _papel, elevation: 10 * t, borderRadius: BorderRadius.circular(18))),
                  Material(type: MaterialType.transparency, child: c),
                ],
              ),
            ),
          );
        },
      );

  Widget _flecha(String llave, IconData icono, String ayuda, VoidCallback? alPulsar) => SizedBox(
        width: 40,
        height: 44,
        child: IconButton(key: ValueKey(llave), tooltip: ayuda, padding: EdgeInsets.zero, color: _tinta2, onPressed: alPulsar, icon: Icon(icono, size: 20)),
      );

  /// Se agarra por el título y nada más: en el cuadro de texto, mantener presionado sigue siendo seleccionar y pegar.
  Widget _observacion(BuildContext _, int i) {
    final o = _obs[i];
    return KeyedSubtree(
      key: o.llave,
      child: _tarjeta([
        Row(
          children: [
            Expanded(
              child: ReorderableDelayedDragStartListener(
                index: i,
                enabled: _obs.length > 1,
                // Con color, aunque sea transparente, también responde en el hueco entre el asa y el texto.
                child: Container(
                  height: 44,
                  color: Colors.transparent,
                  child: Row(
                    children: [
                      Icon(Icons.drag_indicator_rounded, size: 18, color: _gris),
                      const SizedBox(width: 6),
                      Expanded(child: Text('Observación ${i + 1}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _tinta2))),
                    ],
                  ),
                ),
              ),
            ),
            _flecha('dd_obs_sube_$i', Icons.arrow_upward_rounded, 'Subir la observación ${i + 1}', i == 0 ? null : () => _moverObs(i, i - 1)),
            _flecha('dd_obs_baja_$i', Icons.arrow_downward_rounded, 'Bajar la observación ${i + 1}', i == _obs.length - 1 ? null : () => _moverObs(i, i + 1)),
            TextButton(
              onPressed: () => _quitarObs(i),
              style: TextButton.styleFrom(foregroundColor: _rojo, minimumSize: const Size(0, 36)),
              child: const Text('Quitar'),
            ),
          ],
        ),
        TextField(
          key: ValueKey('dd_obs_${o.id}'),
          controller: o.texto,
          minLines: 2,
          maxLines: 6,
          maxLength: 1000,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (v) => _escribirObs(o, v),
          decoration: InputDecoration(
            hintText: 'Ej: los pedidos a crédito de hoy pasan por gerencia',
            counterText: '',
            filled: true,
            fillColor: _hueco,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
          ),
        ),
      ]),
    );
  }

  /// La tasa y los porcentajes.
  List<Widget> _datosDelDia() {
    final t = _e.datosTasa;
    return [
      if (t != null) ...[
        _seccion('Tasa del día'),
        _tarjeta([
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _campoTasa('bcv', 'BCV')),
              const SizedBox(width: 10),
              Expanded(child: _campoTasa('usdt', 'USDT')),
            ],
          ),
          ..._diferencial(t),
        ]),
      ],
      _seccion('Porcentajes del POS', nota: 'Vacío = sin descuento'),
      for (final f in _e.filas.entries)
        _tarjeta([
          Row(
            children: [
              Icon(Icons.percent_rounded, size: 18, color: _acento),
              const SizedBox(width: 6),
              Text(f.value, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _tinta)),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _campoPct('v', f.key, 'Vendedores')),
              if (_e.conGerentes) ...[const SizedBox(width: 10), Expanded(child: _campoPct('g', f.key, 'Gerentes'))],
            ],
          ),
        ]),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 2, 4, 0),
        child: Row(
          children: [
            Icon(Icons.info_outline_rounded, size: 16, color: _gris),
            const SizedBox(width: 6),
            Expanded(child: Text('Aplica para pronto pago.', style: TextStyle(fontSize: 13, color: _gris))),
          ],
        ),
      ),
    ];
  }

  List<Widget> _diferencial(Map<String, dynamic> t) {
    final out = <Widget>[];
    if (aBool(t['ve_calculado'])) {
      final bcv = numeroDia(_e.valor('t', 'bcv')), usdt = numeroDia(_e.valor('t', 'usdt'));
      var v = '--';
      if (bcv != null && usdt != null && bcv > 0 && usdt > 0) {
        v = usdt > bcv
            ? '${(bcv / usdt).toStringAsFixed(2).replaceFirst(RegExp(r'^0'), '')} (${((usdt - bcv) / usdt * 100).toStringAsFixed(2).replaceFirst('.', ',')} %)'
            : 'sin diferencial';
      }
      out.addAll([
        const SizedBox(height: 10),
        Row(children: [Expanded(child: Text('Diferencial entre ambas', style: TextStyle(fontSize: 13, color: _gris))), Text(v, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _tinta, fontFeatures: _tabular))]),
        Text('(USDT − BCV) ÷ USDT × 100. Es de referencia: no cambia el diferencial del día.', style: TextStyle(fontSize: 11.5, color: _gris)),
      ]);
    }
    final puesto = t['puesto'] is Map ? aMapa(t['puesto']) : null;
    if (puesto != null) {
      out.addAll([
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: Text('Puesto hoy', style: TextStyle(fontSize: 13, color: _gris))),
          Text('${aTexto(puesto['valor'])}${aTexto(puesto['pct']).isEmpty ? '' : ' (${aTexto(puesto['pct'])})'}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _tinta)),
        ]),
      ]);
    }
    return out;
  }

  /// La etiqueta de un campo, con su «antes» en ámbar si cambió.
  Widget _rotulo(String g, String k, String texto, String Function(double?) formato) {
    final cambio = _e.cambio(g, k);
    return Row(
      children: [
        Expanded(child: Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _gris))),
        if (cambio) Text('antes ${formato(_e.antesDe(g, k))}', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: _ambar)),
      ],
    );
  }

  Widget _campoTasa(String k, String rotulo) {
    final t = _e.datosTasa!;
    if (!_e.tasaEditable) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(rotulo, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _gris)),
          const SizedBox(height: 6),
          Text('${textoTasaDia(aNumONulo(t[k]))} Bs', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _tinta, fontFeatures: _tabular)),
        ],
      );
    }
    final mal = _e.errorDe('t', k) != null;
    final cambio = _e.cambio('t', k);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _rotulo('t', k, rotulo, textoTasaDia),
        const SizedBox(height: 6),
        TextField(
          key: ValueKey('dd_t_$k'),
          controller: _control('t', k),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (v) => _e.poner('t', k, v),
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _tinta, fontFeatures: _tabular),
          decoration: InputDecoration(
            hintText: '0,00',
            suffixText: 'Bs',
            isDense: true,
            filled: true,
            fillColor: cambio ? _ambarVelo : _hueco,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: mal ? BorderSide(color: _rojo, width: 1.5) : BorderSide.none),
          ),
        ),
      ],
    );
  }

  Widget _campoPct(String g, String k, String rotulo) {
    final mal = _e.errorDe(g, k) != null;
    final cambio = _e.cambio(g, k);
    final c = _control(g, k);
    Widget boton(IconData i, int d, String ayuda) => SizedBox(
          width: 40,
          height: 44,
          child: IconButton(
            key: ValueKey('dd_${g}_${k}_${d > 0 ? 'mas' : 'menos'}'),
            tooltip: ayuda,
            padding: EdgeInsets.zero,
            onPressed: () {
              _e.paso(g, k, d);
              c.text = _e.valor(g, k);
              HapticFeedback.selectionClick();
            },
            icon: Icon(i, color: _tinta2),
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _rotulo(g, k, rotulo, (n) => n == null ? 'sin dcto.' : '${textoDia(n)} %'),
        const SizedBox(height: 6),
        Container(
          decoration: BoxDecoration(
            color: cambio ? _ambarVelo : _hueco,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: mal ? _rojo : Colors.transparent, width: 1.5),
          ),
          child: Row(
            children: [
              boton(Icons.remove_rounded, -1, 'Bajar $rotulo'),
              Expanded(
                child: TextField(
                  key: ValueKey('dd_${g}_$k'),
                  controller: c,
                  textAlign: TextAlign.center,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (v) => _e.poner(g, k, v),
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _tinta, fontFeatures: _tabular),
                  decoration: const InputDecoration(hintText: '—', suffixText: '%', isDense: true, border: InputBorder.none),
                ),
              ),
              boton(Icons.add_rounded, 1, 'Subir $rotulo'),
            ],
          ),
        ),
      ],
    );
  }

  // ── Revisar ────────────────────────────────────────────────

  List<Widget> _revisar() {
    final cambios = _e.cambios;
    final obs = _e.obsCambiaron ? _e.observacionesLimpias : const <String>[];
    return [
      for (final a in _e.avisosTasa)
        Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: _ambarVelo, borderRadius: BorderRadius.circular(14)),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.warning_amber_rounded, size: 20, color: _ambar),
              const SizedBox(width: 8),
              Expanded(child: Text(a, style: TextStyle(fontSize: 14, height: 1.35, fontWeight: FontWeight.w600, color: _ambar))),
            ],
          ),
        ),
      _seccion(cambios.isEmpty ? 'Sin cambios' : 'Lo que cambia'),
      _tarjeta([
        if (cambios.isEmpty)
          Text('No cambiaste nada: se envía el aviso de hoy con lo que ya está.', style: TextStyle(fontSize: 14, height: 1.4, color: _gris))
        else
          for (final c in cambios)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Expanded(child: Text(c.que, style: TextStyle(fontSize: 14, color: _tinta2))),
                  if (c.antes.isNotEmpty) ...[
                    Text(c.antes, style: TextStyle(fontSize: 13.5, color: _gris, decoration: TextDecoration.lineThrough, fontFeatures: _tabular)),
                    Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Icon(Icons.arrow_forward_rounded, size: 16, color: _gris)),
                  ],
                  Text(c.ahora, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _tinta, fontFeatures: _tabular)),
                ],
              ),
            ),
        // Como en la web: la lista tal como va a salir, que es lo único que dice en qué orden quedó.
        for (var i = 0; i < obs.length; i++)
          Padding(padding: const EdgeInsets.only(top: 6), child: Text('${i + 1}. ${obs[i]}', style: TextStyle(fontSize: 14, height: 1.35, color: _tinta2))),
      ]),
      _seccion('Así queda hoy'),
      _tarjeta([
        Row(
          children: [
            const Expanded(flex: 5, child: SizedBox()),
            Expanded(flex: 4, child: Text('Vendedores', textAlign: TextAlign.right, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _gris))),
            if (_e.conGerentes) Expanded(flex: 4, child: Text('Gerentes', textAlign: TextAlign.right, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _gris))),
          ],
        ),
        for (final f in _e.filas.entries)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: _linea))),
            child: Row(
              children: [
                Expanded(flex: 5, child: Text(f.value, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _tinta))),
                Expanded(flex: 4, child: _pctHoy(_e.valor('v', f.key))),
                if (_e.conGerentes) Expanded(flex: 4, child: _pctHoy(_e.valor('g', f.key))),
              ],
            ),
          ),
      ]),
      if (_e.datosTasa != null)
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: _azulVelo, borderRadius: BorderRadius.circular(14)),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline_rounded, size: 18, color: _azul),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Tasa: BCV ${textoTasaDia(numeroDia(_e.valor('t', 'bcv')) ?? aNumONulo(_e.datosTasa!['bcv']))} · USDT ${textoTasaDia(numeroDia(_e.valor('t', 'usdt')) ?? aNumONulo(_e.datosTasa!['usdt']))}. Aplica para pronto pago.',
                  style: TextStyle(fontSize: 13.5, height: 1.35, color: _azul),
                ),
              ),
            ],
          ),
        ),
    ];
  }

  Widget _pctHoy(String v) {
    final n = numeroDia(v);
    return Text(n == null ? '—' : '${textoDia(n)} %',
        textAlign: TextAlign.right, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: n == null ? _gris : _tinta, fontFeatures: _tabular));
  }

  // ── Listo ──────────────────────────────────────────────────

  List<Widget> _listo() => [
        const SizedBox(height: 40),
        Center(
          child: Container(
            width: 88,
            height: 88,
            decoration: BoxDecoration(color: _verdeVelo, shape: BoxShape.circle),
            child: Icon(Icons.check_rounded, size: 52, color: _verde),
          ),
        ),
        const SizedBox(height: 18),
        Text('Descuentos del día guardados', textAlign: TextAlign.center, style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: _tinta)),
        const SizedBox(height: 8),
        Text('El aviso de hoy salió a los grupos de las reglas, y el POS ya cobra con esto.', textAlign: TextAlign.center, style: TextStyle(fontSize: 15, height: 1.4, color: _gris)),
        const SizedBox(height: 26),
        SizedBox(
          height: 52,
          child: FilledButton(
            key: const ValueKey('dd_listo'),
            onPressed: () => Navigator.of(context).pop('Descuentos del día guardados.'),
            style: FilledButton.styleFrom(backgroundColor: _verde, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
            child: const Text('Listo', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          ),
        ),
        TextButton(
          onPressed: () {
            _e.seguirEditando();
            _sincronizar();
          },
          child: const Text('Seguir editando'),
        ),
      ];
}
