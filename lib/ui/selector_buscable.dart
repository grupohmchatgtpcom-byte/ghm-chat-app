import 'package:flutter/material.dart';

import 'apariencia.dart';
import 'tema.dart';

String _normBusq(String t) {
  const de = 'áàäâãéèëêíìïîóòöôõúùüûñç';
  const a = 'aaaaaeeeeiiiiooooouuuunc';
  final b = StringBuffer();
  for (final r in t.toLowerCase().runes) {
    final c = String.fromCharCode(r);
    final i = de.indexOf(c);
    b.write(i >= 0 ? a[i] : c);
  }
  return b.toString();
}

final class _Elegido<T> {
  const _Elegido(this.valor);
  final T valor;
}

/// Selector desplegable buscable (equivalente móvil a Select2):
/// muestra el valor actual en un botón limpio y abre una hoja modal con buscador sin acentos.
class SelectorBuscable<T> extends StatelessWidget {
  const SelectorBuscable({
    super.key,
    this.llave,
    required this.valor,
    required this.opciones,
    required this.alElegir,
    this.tituloHoja,
    this.hintTexto,
    this.placeholderBusqueda = 'Buscar…',
    this.compacto = false,
    this.habilitado = true,
  });

  final Key? llave;
  final T? valor;
  final List<(T, String)> opciones;
  final ValueChanged<T> alElegir;
  final String? tituloHoja;
  final String? hintTexto;
  final String placeholderBusqueda;
  final bool compacto;
  final bool habilitado;

  @override
  Widget build(BuildContext context) {
    final indice = opciones.indexWhere((o) => o.$1 == valor);
    final elegido = indice >= 0 ? opciones[indice] : null;
    final textoMostrado = elegido?.$2 ??
        hintTexto ??
        opciones.where((o) => o.$1 == null).firstOrNull?.$2 ??
        'Elige…';
    final esVacio = elegido == null || elegido.$1 == null || elegido.$1 == '' || elegido.$1 == 0;
    final alto = compacto ? 34.0 : 48.0;
    final radio = compacto ? 18.0 : 12.0;

    return Semantics(
      button: true,
      enabled: habilitado,
      label: tituloHoja ?? textoMostrado,
      child: Material(
        color: habilitado ? pal.tarjeta : pal.superficie,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radio),
          side: BorderSide(color: pal.borde),
        ),
        child: InkWell(
          key: llave,
          borderRadius: BorderRadius.circular(radio),
          onTap: habilitado && opciones.isNotEmpty
              ? () async {
                  final res = await showModalBottomSheet<_Elegido<T>>(
                    context: context,
                    isScrollControlled: true,
                    backgroundColor: pal.tarjeta,
                    shape: const RoundedRectangleBorder(
                      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
                    ),
                    builder: (_) => _HojaSelectorBuscable<T>(
                      titulo: tituloHoja ?? 'Seleccionar',
                      placeholder: placeholderBusqueda,
                      valorActual: valor,
                      opciones: opciones,
                    ),
                  );
                  if (res != null) {
                    alElegir(res.valor);
                  }
                }
              : null,
          child: Container(
            height: alto,
            padding: EdgeInsets.symmetric(horizontal: compacto ? 11 : 12),
            alignment: Alignment.centerLeft,
            child: Row(
              mainAxisSize: compacto ? MainAxisSize.min : MainAxisSize.max,
              children: [
                if (compacto)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 190),
                    child: Text(
                      textoMostrado,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: habilitado ? pal.tinta : pal.gris2,
                      ),
                    ),
                  )
                else
                  Expanded(
                    child: Text(
                      textoMostrado,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: !habilitado
                            ? pal.gris2
                            : (esVacio ? pal.gris : pal.tinta),
                      ),
                    ),
                  ),
                const SizedBox(width: 4),
                Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: compacto ? 18 : 22,
                  color: habilitado ? pal.gris : pal.gris2,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HojaSelectorBuscable<T> extends StatefulWidget {
  const _HojaSelectorBuscable({
    required this.titulo,
    required this.placeholder,
    required this.valorActual,
    required this.opciones,
  });

  final String titulo;
  final String placeholder;
  final T? valorActual;
  final List<(T, String)> opciones;

  @override
  State<_HojaSelectorBuscable<T>> createState() => _HojaSelectorBuscableState<T>();
}

class _HojaSelectorBuscableState<T> extends State<_HojaSelectorBuscable<T>> {
  final _ctrl = TextEditingController();
  late final List<({(T, String) op, String norm})> _indexadas;
  String _q = '';

  @override
  void initState() {
    super.initState();
    _indexadas = [
      for (final op in widget.opciones) (op: op, norm: _normBusq(op.$2)),
    ];
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palabras = _normBusq(_q.trim()).split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    final filtradas = palabras.isEmpty
        ? _indexadas
        : _indexadas.where((item) => palabras.every(item.norm.contains)).toList();
    final mq = MediaQuery.of(context);
    final altoMax = mq.size.height * 0.78;

    return AnimatedPadding(
      duration: const Duration(milliseconds: 120),
      padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: altoMax),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(top: 10, bottom: 6),
                decoration: BoxDecoration(color: pal.borde, borderRadius: BorderRadius.circular(2)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.titulo,
                        style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: pal.tinta),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Cerrar',
                      icon: Icon(Icons.close_rounded, color: pal.gris),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                child: TextField(
                  key: const ValueKey('selector_buscable_q'),
                  controller: _ctrl,
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  onChanged: (v) => setState(() => _q = v),
                  style: TextStyle(fontSize: 15, color: pal.tinta),
                  decoration: InputDecoration(
                    hintText: widget.placeholder,
                    prefixIcon: Icon(Icons.search_rounded, color: pal.gris),
                    suffixIcon: _q.isEmpty
                        ? null
                        : IconButton(
                            icon: Icon(Icons.close_rounded, color: pal.gris),
                            onPressed: () {
                              _ctrl.clear();
                              setState(() => _q = '');
                            },
                          ),
                    isDense: true,
                    filled: true,
                    fillColor: pal.superficie,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: pal.borde),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: pal.borde),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: azulGhm, width: 1.5),
                    ),
                  ),
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: filtradas.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(28),
                        child: Text(
                          'Sin coincidencias',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: pal.gris),
                        ),
                      )
                    : ListView.builder(
                        shrinkWrap: true,
                        itemCount: filtradas.length,
                        itemBuilder: (context, index) {
                          final item = filtradas[index].op;
                          final sel = item.$1 == widget.valorActual;
                          return ListTile(
                            dense: true,
                            selected: sel,
                            selectedTileColor: pal.claro(const Color(0xFFEFF6FF)),
                            title: Text(
                              item.$2,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: sel ? FontWeight.w800 : FontWeight.w500,
                                color: sel ? pal.oscuro(azulGhm) : pal.tinta,
                              ),
                            ),
                            trailing: sel ? Icon(Icons.check_rounded, color: pal.oscuro(azulGhm), size: 20) : null,
                            onTap: () => Navigator.of(context).pop(_Elegido<T>(item.$1)),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
