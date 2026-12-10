import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../modelos/util.dart';
import 'apariencia.dart';
import 'texto_con_formato.dart' show normalNombre;

/// Una opción de un filtro del catálogo. `id` es texto porque «Sin marca» no es un número; [detalle] va debajo del nombre (la
/// categoría de una referencia).
class OpcionDeFiltro {
  const OpcionDeFiltro({required this.id, required this.nombre, this.detalle = ''});

  final String id;
  final String nombre;
  final String detalle;
}

/// Las opciones como las manda el servidor (`id`, `nombre` y, si la hay, `detalle`).
List<OpcionDeFiltro> opcionesDeFiltro(dynamic v) => [
      for (final m in aListaDeMapas(v)) OpcionDeFiltro(id: aTexto(m['id']), nombre: aTexto(m['nombre']), detalle: aTexto(m['detalle'])),
    ];

/// El nombre de lo elegido; vacío si no hay nada elegido o ya no está en la lista.
String nombreDeFiltro(List<OpcionDeFiltro> opciones, String id) {
  if (id.isEmpty) return '';
  for (final o in opciones) {
    if (o.id == id) return o.nombre;
  }
  return '';
}

/// Texto corto para resumir una o varias opciones marcadas en un checklist (p. ej. «Voltex», «Voltex, Venoco» o «Voltex +2»).
String resumenDeFiltro(List<OpcionDeFiltro> opciones, List<String> elegidas) {
  if (elegidas.isEmpty) return '';
  final nombres = <String>[
    for (final id in elegidas)
      if (nombreDeFiltro(opciones, id).isNotEmpty) nombreDeFiltro(opciones, id),
  ];
  if (nombres.isEmpty) return '${elegidas.length}';
  if (nombres.length == 1) return nombres.first;
  if (nombres.length == 2) return '${nombres[0]}, ${nombres[1]}';
  return '${nombres.first} +${nombres.length - 1}';
}

/// Checklist para marcar varias opciones a la vez (categorías, marcas…), con buscador, «Limpiar» y botón de confirmación.
/// Devuelve la lista de ids marcados (vacía = [todas]), o `null` si se cerró deslizando sin aplicar.
Future<List<String>?> elegirVariasDeLista(
  BuildContext context, {
  required String titulo,
  required String todas,
  required List<OpcionDeFiltro> opciones,
  required List<String> elegidas,
}) {
  return showModalBottomSheet<List<String>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: pal.tarjeta,
    builder: (_) => _HojaChecklistDeLista(titulo: titulo, todas: todas, opciones: opciones, elegidas: elegidas),
  );
}

class _HojaChecklistDeLista extends StatefulWidget {
  const _HojaChecklistDeLista({
    required this.titulo,
    required this.todas,
    required this.opciones,
    required this.elegidas,
  });

  final String titulo;
  final String todas;
  final List<OpcionDeFiltro> opciones;
  final List<String> elegidas;

  @override
  State<_HojaChecklistDeLista> createState() => _HojaChecklistDeListaState();
}

class _HojaChecklistDeListaState extends State<_HojaChecklistDeLista> {
  late final List<String> _sel = [
    for (final id in widget.elegidas)
      if (id.isNotEmpty && widget.opciones.any((o) => o.id == id)) id,
  ];
  final _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  void _alternar(String id) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_sel.contains(id)) {
        _sel.remove(id);
      } else {
        _sel.add(id);
      }
    });
  }

  void _limpiarSeleccion() {
    HapticFeedback.selectionClick();
    setState(_sel.clear);
  }

  @override
  Widget build(BuildContext context) {
    final q = normalNombre(_q.text.trim());
    final visibles = <OpcionDeFiltro>[
      for (final o in widget.opciones)
        if (q.isEmpty || normalNombre('${o.nombre} ${o.detalle}').contains(q)) o,
    ];
    final todasVisiblesMarcadas = visibles.isNotEmpty && visibles.every((o) => _sel.contains(o.id));
    final n = _sel.length;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      n == 0 ? widget.titulo : '${widget.titulo} · $n',
                      style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: pal.tinta),
                    ),
                  ),
                  if (visibles.length > 1)
                    TextButton(
                      key: const ValueKey('filtro_checklist_todas'),
                      onPressed: todasVisiblesMarcadas
                          ? null
                          : () {
                              HapticFeedback.selectionClick();
                              setState(() {
                                for (final o in visibles) {
                                  if (!_sel.contains(o.id)) _sel.add(o.id);
                                }
                              });
                            },
                      child: Text(q.isEmpty ? 'Todas' : 'Marcar visibles'),
                    ),
                  TextButton(
                    key: const ValueKey('filtro_checklist_limpiar'),
                    onPressed: n == 0 ? null : _limpiarSeleccion,
                    child: const Text('Limpiar'),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: TextField(
                key: const ValueKey('filtro_checklist_buscar'),
                controller: _q,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'Buscar ${widget.titulo.toLowerCase()}',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _q.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Limpiar búsqueda',
                          onPressed: () {
                            _q.clear();
                            setState(() {});
                          },
                          icon: const Icon(Icons.close_rounded, size: 18),
                        ),
                  isDense: true,
                  filled: true,
                  fillColor: pal.superficie,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                ),
              ),
            ),
            if (visibles.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
                child: Text('Ninguna coincide.', style: TextStyle(fontSize: 14, color: pal.gris)),
              )
            else
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                  itemCount: visibles.length + (q.isEmpty ? 1 : 0),
                  itemBuilder: (context, idx) {
                    if (q.isEmpty && idx == 0) {
                      final sinFiltro = _sel.isEmpty;
                      return Material(
                        color: sinFiltro ? pal.claro(const Color(0xFFEFF6FF)) : Colors.transparent,
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          key: const ValueKey('filtro_checklist_sin_filtro'),
                          borderRadius: BorderRadius.circular(12),
                          onTap: _limpiarSeleccion,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 48),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(4, 2, 12, 2),
                              child: Row(
                                children: [
                                  Checkbox(
                                    value: sinFiltro,
                                    activeColor: pal.azulPrimario,
                                    onChanged: (_) => _limpiarSeleccion(),
                                  ),
                                  Expanded(
                                    child: Text(
                                      widget.todas,
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: sinFiltro ? FontWeight.w700 : FontWeight.w500,
                                        color: pal.tinta,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    }
                    final o = visibles[q.isEmpty ? idx - 1 : idx];
                    final marcado = _sel.contains(o.id);
                    return Semantics(
                      checked: marcado,
                      button: true,
                      label: o.nombre,
                      excludeSemantics: true,
                      child: Material(
                        color: marcado ? pal.claro(const Color(0xFFEFF6FF)) : Colors.transparent,
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          key: ValueKey('filtro_chk_${o.id}'),
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => _alternar(o.id),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 48),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(4, 2, 12, 2),
                              child: Row(
                                children: [
                                  Checkbox(
                                    value: marcado,
                                    activeColor: pal.azulPrimario,
                                    onChanged: (_) => _alternar(o.id),
                                  ),
                                  Expanded(
                                    child: Column(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          o.nombre,
                                          style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: marcado ? FontWeight.w700 : FontWeight.w500,
                                            color: pal.tinta,
                                          ),
                                        ),
                                        if (o.detalle.isNotEmpty)
                                          Text(o.detalle, style: TextStyle(fontSize: 12.5, color: pal.gris)),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                decoration: BoxDecoration(border: Border(top: BorderSide(color: pal.borde))),
                child: FilledButton(
                  key: const ValueKey('filtro_checklist_aplicar'),
                  onPressed: () => Navigator.of(context).pop(List<String>.of(_sel)),
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 48), backgroundColor: pal.azulPrimario),
                  child: Text(
                    n == 0 ? widget.todas : (n == 1 ? 'Aplicar (1 seleccionada)' : 'Aplicar ($n seleccionadas)'),
                    style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// La lista de un filtro, con su buscador, como los cajones del POS web. Devuelve el id elegido; vacío es [todas], y null
/// que se cerró sin elegir.
Future<String?> elegirDeLista(
  BuildContext context, {
  required String titulo,
  required String todas,
  required List<OpcionDeFiltro> opciones,
  required String elegida,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: pal.tarjeta,
    builder: (_) => _HojaDeLista(titulo: titulo, todas: todas, opciones: opciones, elegida: elegida),
  );
}

class _HojaDeLista extends StatefulWidget {
  const _HojaDeLista({required this.titulo, required this.todas, required this.opciones, required this.elegida});

  final String titulo;
  final String todas;
  final List<OpcionDeFiltro> opciones;
  final String elegida;

  @override
  State<_HojaDeLista> createState() => _HojaDeListaState();
}

class _HojaDeListaState extends State<_HojaDeLista> {
  final _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = normalNombre(_q.text.trim());
    final lista = <OpcionDeFiltro>[
      if (q.isEmpty) OpcionDeFiltro(id: '', nombre: widget.todas),
      for (final o in widget.opciones)
        if (q.isEmpty || normalNombre('${o.nombre} ${o.detalle}').contains(q)) o,
    ];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: Text(widget.titulo, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: pal.tinta)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
              child: TextField(
                controller: _q,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'Buscar ${widget.titulo.toLowerCase()}',
                  prefixIcon: const Icon(Icons.search_rounded),
                  isDense: true,
                  filled: true,
                  fillColor: pal.superficie,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                ),
              ),
            ),
            if (lista.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
                child: Text('Ninguna coincide.', style: TextStyle(fontSize: 14, color: pal.gris)),
              )
            else
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(bottom: 12),
                  itemCount: lista.length,
                  itemBuilder: (context, i) {
                    final o = lista[i];
                    return ListTile(
                      dense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
                      title: Text(o.nombre, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: pal.tinta)),
                      subtitle: o.detalle.isEmpty ? null : Text(o.detalle, style: TextStyle(fontSize: 12.5, color: pal.gris)),
                      trailing: o.id == widget.elegida ? Icon(Icons.check_rounded, color: pal.azulPrimario) : null,
                      onTap: () => Navigator.of(context).pop(o.id),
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

/// El botón de un filtro, como los del POS web: su nombre o, con algo elegido, el valor debajo y el ✕ para quitarlo.
class BotonDeFiltro extends StatelessWidget {
  const BotonDeFiltro({super.key, required this.titulo, required this.valor, required this.alTocar, required this.alQuitar});

  final String titulo;

  /// El nombre de lo elegido; vacío, sin filtro.
  final String valor;
  final VoidCallback alTocar;
  final VoidCallback alQuitar;

  @override
  Widget build(BuildContext context) {
    final activo = valor.isNotEmpty;
    return Semantics(
      button: true,
      label: activo ? '$titulo: $valor' : titulo,
      child: Material(
        color: activo ? pal.azulPrimario : pal.superficie,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: activo ? pal.azulPrimario : pal.borde)),
        child: InkWell(
          onTap: alTocar,
          child: SizedBox(
            height: alturaBotonFiltro,
            child: Row(
              children: [
                const SizedBox(width: 10),
                Expanded(
                  child: activo
                      ? Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, height: 1.2, color: Color(0xE6FFFFFF))),
                            Text(valor, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, height: 1.2, fontWeight: FontWeight.w700, color: Colors.white)),
                          ],
                        )
                      : Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.tinta)),
                ),
                if (activo)
                  Semantics(
                    button: true,
                    label: 'Quitar el filtro de ${titulo.toLowerCase()}',
                    child: InkWell(
                      onTap: alQuitar,
                      child: const SizedBox(width: 40, height: alturaBotonFiltro, child: Icon(Icons.close_rounded, size: 18, color: Colors.white)),
                    ),
                  )
                else
                  Padding(padding: const EdgeInsets.only(right: 6), child: Icon(Icons.expand_more_rounded, size: 19, color: pal.gris)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// El alto de los botones de filtro: los 48 dp de un toque cómodo.
const double alturaBotonFiltro = 48;

/// «Promociones» (el botón del POS web de 8019be82): no abre una lista, enciende y apaga. Va en el ámbar de la etiqueta
/// PROMOCIÓN de las tarjetas: claro apagado, lleno encendido. Encendido dice cuántas se pueden vender ([largo], o [corto]
/// si no cabe, como la web) y lleva el ✕ para apagarlo.
class BotonPromociones extends StatelessWidget {
  const BotonPromociones({super.key, required this.activo, required this.largo, required this.corto, required this.alTocar, required this.alQuitar});

  final bool activo;
  final String largo;
  final String corto;
  final VoidCallback alTocar;
  final VoidCallback alQuitar;

  /// El ámbar del botón de la web (#b45309, el mismo del POS de «Vender»): lleno, con la letra blanca a más de 5:1, de día
  /// y de noche. Apagado, el velo y la letra de la pastilla «Máx. 2 por cliente al mes» de las tarjetas.
  static const ambar = Color(0xFFB45309);
  static const _letraClara = Color(0xFF92400E);
  static const _velo = Color(0xFFFEF3C7);
  static const _borde = Color(0xFFFCD34D);
  static const _valor = TextStyle(fontSize: 13, height: 1.2, fontWeight: FontWeight.w700, color: Colors.white);

  @override
  Widget build(BuildContext context) {
    final letra = pal.oscuro(_letraClara);
    final valor = largo.isEmpty ? corto : largo;
    // De noche el borde no grita más que el de los otros tres: el ámbar, apagado hacia la tarjeta.
    final borde = activo ? ambar : (pal.nocturno ? Color.lerp(ambar, pal.tarjeta, 0.35)! : _borde);
    return Semantics(
      button: true,
      toggled: activo,
      label: activo && valor.isNotEmpty ? 'Promociones: $valor' : 'Promociones',
      child: Material(
        color: activo ? ambar : pal.claro(_velo),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: borde)),
        child: InkWell(
          onTap: alTocar,
          child: SizedBox(
            height: alturaBotonFiltro,
            child: Row(
              children: [
                const SizedBox(width: 10),
                if (!activo) ...[Icon(Icons.redeem_rounded, size: 18, color: letra), const SizedBox(width: 6)],
                Expanded(
                  child: activo
                      ? LayoutBuilder(
                          builder: (context, c) => Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Promociones', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, height: 1.2, color: Color(0xE6FFFFFF))),
                              Text(_cabe(context, largo, c.maxWidth) ? largo : corto, maxLines: 1, overflow: TextOverflow.ellipsis, style: _valor),
                            ],
                          ),
                        )
                      : Text('Promociones', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: letra)),
                ),
                if (activo)
                  Semantics(
                    button: true,
                    label: 'Quitar el filtro de promociones',
                    child: InkWell(
                      onTap: alQuitar,
                      child: const SizedBox(width: 40, height: alturaBotonFiltro, child: Icon(Icons.close_rounded, size: 18, color: Colors.white)),
                    ),
                  )
                else
                  const SizedBox(width: 8),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// ¿Cabe [texto] en [ancho] con la letra que de verdad pinta el valor (la de la app, con su tamaño en el teléfono)?
  static bool _cabe(BuildContext context, String texto, double ancho) {
    if (texto.isEmpty) return false;
    final tp = TextPainter(
      text: TextSpan(text: texto, style: DefaultTextStyle.of(context).style.merge(_valor)),
      maxLines: 1,
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final cabe = tp.width <= ancho;
    tp.dispose();
    return cabe;
  }
}
