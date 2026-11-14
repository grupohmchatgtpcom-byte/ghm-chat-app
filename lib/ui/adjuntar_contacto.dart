import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../modelos/util.dart';
import 'adjuntar.dart';
import 'apariencia.dart';
import 'avatar.dart';

/// La pestaña Contacto, como la de Telegram: «Buscar contactos» y la lista con la cara, el nombre y el teléfono. En el
/// chat es compartir la ficha de un compañero (lo que hacía `ElegirContactoPantalla`): tocar uno pregunta y lo manda.
class PestanaContacto extends StatefulWidget {
  const PestanaContacto({
    super.key,
    required this.buscar,
    required this.destino,
    required this.scroll,
    required this.terminar,
    required this.expandir,
  });

  final Future<List<Map<String, dynamic>>> Function(String busqueda) buscar;
  final String destino;
  final ScrollController scroll;
  final void Function(Adjuntado) terminar;

  /// Al buscar, la hoja sube entera (el teclado taparía la lista).
  final VoidCallback expandir;

  @override
  State<PestanaContacto> createState() => _PestanaContactoState();
}

class _PestanaContactoState extends State<PestanaContacto> {
  List<Map<String, dynamic>> _gente = const [];
  bool _cargando = true;
  String? _error;
  String _q = '';
  Timer? _espera;
  int _vuelta = 0;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _espera?.cancel();
    super.dispose();
  }

  Future<void> _cargar() async {
    final v = ++_vuelta;
    setState(() => _cargando = true);
    try {
      final lista = [...await widget.buscar(_q)]
        ..sort((a, b) => aTexto(a['nombre_display']).toLowerCase().compareTo(aTexto(b['nombre_display']).toLowerCase()));
      if (!mounted || v != _vuelta) return;
      setState(() {
        _gente = lista;
        _error = null;
        _cargando = false;
      });
    } catch (e) {
      if (!mounted || v != _vuelta) return;
      setState(() {
        _error = e is ApiError ? (e.sinRed ? '${e.avisoCorto}.' : e.mensaje) : 'No se pudo cargar la lista.';
        _cargando = false;
      });
    }
  }

  Future<void> _elegir(Map<String, dynamic> p) async {
    final nombre = aTexto(p['nombre_display']).trim();
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('¿Compartir este contacto?'),
        content: Text('Se manda la ficha de $nombre a ${widget.destino}.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Compartir')),
        ],
      ),
    );
    if (ok == true && mounted) widget.terminar(AdjuntarContacto(p));
  }

  @override
  Widget build(BuildContext context) {
    final gente = _gente;
    // Sin nadie que enseñar: las filas grises, el error o «Nadie con ese nombre», en su tarjeta.
    final sinGente = <Widget>[
      if (_cargando) ...[for (var i = 0; i < 6; i++) const FilaEsqueleto()],
      if (!_cargando && _error != null)
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: pal.gris)),
              TextButton(onPressed: _cargar, child: const Text('Reintentar')),
            ],
          ),
        ),
      if (!_cargando && _error == null)
        Padding(padding: const EdgeInsets.all(18), child: Text('Nadie con ese nombre.', textAlign: TextAlign.center, style: TextStyle(color: pal.gris))),
    ];
    return CustomScrollView(
      controller: widget.scroll,
      slivers: [
        SliverToBoxAdapter(
          child: BuscadorAdjuntar(
            pista: 'Buscar contactos',
            alTocar: widget.expandir,
            alCambiar: (v) {
              _q = v;
              _espera?.cancel();
              _espera = Timer(const Duration(milliseconds: 350), _cargar);
            },
          ),
        ),
        if (_cargando && gente.isNotEmpty)
          SliverToBoxAdapter(child: LinearProgressIndicator(minHeight: 2, color: pal.tgAzul, backgroundColor: Colors.transparent)),
        if (gente.isEmpty)
          SliverToBoxAdapter(child: TarjetaAdjuntar(margen: const EdgeInsets.fromLTRB(8, 6, 8, 0), children: sinGente))
        else
          // Sin texto, el servidor manda hasta 500: una fila por persona, armada (y con su foto) solo cuando se ve, como la
          // lista de antes (`ElegirContactoPantalla`).
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
            sliver: SliverList.builder(
              itemCount: gente.length,
              itemBuilder: (context, i) => CeldaDeTarjeta(
                key: ValueKey('contacto_${gente[i]['id']}'),
                primera: i == 0,
                ultima: i == gente.length - 1,
                child: _FilaContacto(persona: gente[i], alTocar: () => _elegir(gente[i])),
              ),
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 12)),
      ],
    );
  }
}

class _FilaContacto extends StatelessWidget {
  const _FilaContacto({required this.persona, required this.alTocar});

  final Map<String, dynamic> persona;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final p = persona;
    final nombre = aTexto(p['nombre_display']).trim();
    final telefono = aTexto(p['telefono']).trim();
    final cargo = aTexto(p['cargo']).trim().isNotEmpty ? aTexto(p['cargo']).trim() : aTexto(p['rol']).trim();
    final linea = telefono.isNotEmpty ? (cargo.isNotEmpty ? '$telefono · $cargo' : telefono) : cargo;
    return InkWell(
      onTap: alTocar,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Row(
          children: [
            Avatar(id: aInt(p['id']), titulo: nombre, radio: 23, foto: aTexto(p['foto']), usuarioId: aInt(p['id'])),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(nombre, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: pal.tinta)),
                  if (linea.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(linea, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, color: pal.gris)),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
