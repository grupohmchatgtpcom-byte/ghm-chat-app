import 'package:flutter/material.dart';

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
            height: 44,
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
                      child: const SizedBox(width: 34, height: 44, child: Icon(Icons.close_rounded, size: 17, color: Colors.white)),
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
