import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../pantallas/visor_imagenes.dart';
import 'apariencia.dart';
import 'ficha_comun.dart';
import 'ficha_tarjetas.dart' show ContextoFicha;

// Tarjeta de «Actualización de precios» y «Cambio por diferencial» en los 3 grupos corporativos (28 nov 2026,
// `App\Productos\AvisoPrecioProducto`): foto del producto, código SKU, precio antes (tachado) → después y buscador paginado
// cuando el lote tiene más productos.

class TarjetaPrecioProducto extends StatelessWidget {
  const TarjetaPrecioProducto({super.key, required this.ficha, required this.c, required this.comentar});

  final FichaAccion ficha;
  final ContextoFicha c;
  final Widget comentar;

  @override
  Widget build(BuildContext context) {
    final s = ficha.snapshot;
    final origen = txt(s, 'origen');
    final esDif = origen == 'diferencial';
    final origenLabel = txt(s, 'origen_label').isNotEmpty
        ? txt(s, 'origen_label')
        : (esDif ? 'Cambio por diferencial' : (origen == 'progresiva' ? 'Actualización progresiva' : 'Ficha de producto'));
    final canalLabel = txt(s, 'canal_label');
    final tituloBase = txt(s, 'titulo').isNotEmpty ? txt(s, 'titulo') : (esDif ? 'Cambio de precios por diferencial' : 'Actualización de precios');
    final items = aListaDeMapas(s['items']);
    final totalProd = aInt(s['total_productos']) > 0 ? aInt(s['total_productos']) : items.length;
    final loteId = aInt(s['lote_id']) > 0 ? aInt(s['lote_id']) : ficha.entidadId;
    final nota = txt(s, 'nota');
    final dif = aMapa(s['diferencial']);
    final quien = txt(s, 'quien');
    final cuando = [txt(s, 'fecha'), txt(s, 'hora')].where((x) => x.isNotEmpty).join(' · ');

    final tonoOrigen = esDif
        ? tonoAmbar
        : (origen == 'progresiva' ? tonoAzul : tonoVerde);

    return CajaFicha(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CabeceraFicha(
            icono: esDif ? '📈' : '💲',
            titulo: origenLabel,
            color: esDif ? const Color(0xFFB45309) : const Color(0xFF15803D),
            sello: canalLabel.isEmpty ? null : Sello(canalLabel, tonoOrigen),
            envolver: true,
          ),
          Text(
            totalProd > 1 ? '$tituloBase · $totalProd productos' : tituloBase,
            style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, height: 1.25, color: pal.tinta),
          ),
          if (dif.isNotEmpty && (aBool(dif['cambio_dia']) || aBool(dif['cambio_cashea'])))
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: tonoAmbar.fondo,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: tonoAmbar.borde),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (aBool(dif['cambio_dia']))
                    _FilaDiferencial(
                      etiqueta: '📊 Diferencial del día',
                      antes: txt(dif, 'dia_antes_txt'),
                      despues: txt(dif, 'dia_despues_txt'),
                    ),
                  if (aBool(dif['cambio_dia']) && aBool(dif['cambio_cashea'])) const SizedBox(height: 4),
                  if (aBool(dif['cambio_cashea']))
                    _FilaDiferencial(
                      etiqueta: '⚡ Diferencial Cashea',
                      antes: txt(dif, 'cashea_antes_txt'),
                      despues: txt(dif, 'cashea_despues_txt'),
                    ),
                ],
              ),
            ),
          if (nota.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: pal.claro(const Color(0xFFF8FAFC)),
                borderRadius: BorderRadius.circular(8),
                border: Border(left: const BorderSide(color: Color(0xFF0284C7), width: 3)),
              ),
              child: Text('📝 Nota: $nota', style: TextStyle(fontSize: 12.5, height: 1.35, color: pal.tinta)),
            ),
          const SizedBox(height: 8),
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(height: 7),
            _ItemProductoPrecio(item: items[i], destacado: totalProd == 1),
          ],
          if (quien.isNotEmpty || cuando.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.only(top: 6),
              decoration: BoxDecoration(border: Border(top: BorderSide(color: pal.rayaSuave))),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 8,
                runSpacing: 2,
                children: [
                  if (quien.isNotEmpty) Text('👤 $quien', style: TextStyle(fontSize: 11.5, color: pal.gris)),
                  if (cuando.isNotEmpty) Text(cuando, style: TextStyle(fontSize: 11.5, color: pal.gris)),
                ],
              ),
            ),
          ],
          if (loteId > 0 && (totalProd > items.length || totalProd > 2)) ...[
            const SizedBox(height: 8),
            BotonFicha(
              key: ValueKey('ficha_ver_lote_precio_$loteId'),
              texto: totalProd > items.length ? '🔍 Ver los $totalProd productos' : '🔍 Ver detalle completo',
              claro: false,
              alTocar: () => _abrirHojaLote(context, c.api, loteId, tituloBase, canalLabel),
            ),
          ],
          comentar,
        ],
      ),
    );
  }
}

class _FilaDiferencial extends StatelessWidget {
  const _FilaDiferencial({required this.etiqueta, required this.antes, required this.despues});

  final String etiqueta;
  final String antes;
  final String despues;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 6,
      runSpacing: 2,
      children: [
        Text(etiqueta, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: tonoAmbar.letra)),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              antes.isEmpty ? '—' : antes,
              style: TextStyle(fontSize: 11.5, decoration: TextDecoration.lineThrough, color: tonoAmbar.letra),
            ),
            Text(' → ', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: tonoAmbar.letra)),
            Text(despues.isEmpty ? '—' : despues, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: tonoAmbar.letra)),
          ],
        ),
      ],
    );
  }
}

class _ItemProductoPrecio extends StatelessWidget {
  const _ItemProductoPrecio({required this.item, required this.destacado});

  final Map<String, dynamic> item;
  final bool destacado;

  @override
  Widget build(BuildContext context) {
    final sku = txt(item, 'sku');
    final marca = txt(item, 'marca');
    final nombre = txt(item, 'nombre').isEmpty ? 'Producto' : txt(item, 'nombre');
    final tiendas = txt(item, 'tiendas');
    final imagen = txt(item, 'imagen');
    final cambios = aListaDeMapas(item['cambios']);
    final medidaFoto = destacado ? 58.0 : 44.0;

    return Container(
      padding: EdgeInsets.all(destacado ? 10 : 8.5),
      decoration: BoxDecoration(
        color: pal.claro(const Color(0xFFF8FAFC)),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: pal.borde),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _MiniaturaProducto(imagen: imagen, nombre: nombre, medida: medidaFoto),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (sku.isNotEmpty || marca.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 2,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (sku.isNotEmpty)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                decoration: BoxDecoration(
                                  color: pal.claro(const Color(0xFFE2E8F0)),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Text(
                                  sku,
                                  style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, fontFamily: 'monospace', color: pal.tinta),
                                ),
                              ),
                            if (marca.isNotEmpty)
                              Text(marca, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: pal.gris)),
                          ],
                        ),
                      ),
                    Text(nombre, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, height: 1.25, color: pal.tinta)),
                    if (tiendas.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text('🏪 $tiendas', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: pal.gris)),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (cambios.isNotEmpty) ...[
            const SizedBox(height: 7),
            for (var j = 0; j < cambios.length; j++) ...[
              if (j > 0) const SizedBox(height: 4),
              _FilaCambioPrecio(cambio: cambios[j]),
            ],
          ],
        ],
      ),
    );
  }
}

class _MiniaturaProducto extends StatelessWidget {
  const _MiniaturaProducto({required this.imagen, required this.nombre, required this.medida});

  final String imagen;
  final String nombre;
  final double medida;

  @override
  Widget build(BuildContext context) {
    if (imagen.isEmpty) {
      return Container(
        width: medida,
        height: medida,
        decoration: BoxDecoration(
          color: pal.tarjeta,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: pal.borde),
        ),
        alignment: Alignment.center,
        child: const Text('📦', style: TextStyle(fontSize: 20)),
      );
    }
    final url = urlDelSitio(imagen);
    return GestureDetector(
      onTap: () => verImagenes(context, [NetworkImage(url)], titulo: nombre),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(9),
        child: Container(
          width: medida,
          height: medida,
          decoration: BoxDecoration(color: pal.tarjeta, border: Border.all(color: pal.borde), borderRadius: BorderRadius.circular(9)),
          child: FotoDeRed(url, fit: BoxFit.contain),
        ),
      ),
    );
  }
}

class _FilaCambioPrecio extends StatelessWidget {
  const _FilaCambioPrecio({required this.cambio});

  final Map<String, dynamic> cambio;

  @override
  Widget build(BuildContext context) {
    final etiqueta = txt(cambio, 'etiqueta').isNotEmpty
        ? txt(cambio, 'etiqueta')
        : (txt(cambio, 'codigo').isNotEmpty ? txt(cambio, 'codigo') : 'Precio');
    final antes = aNumONulo(cambio['antes']);
    final despues = aNumONulo(cambio['despues']);
    final efModo = txt(cambio, 'efectivo_modo');
    final efAntes = aNumONulo(cambio['efectivo_antes']);
    final efDespues = aNumONulo(cambio['efectivo_despues']);

    Widget? pastillaDelta;
    if (despues != null) {
      if (antes == null || antes <= 0) {
        pastillaDelta = const Sello('Nuevo', tonoAzul);
      } else {
        final pct = ((despues - antes) / antes) * 100;
        if (pct.abs() >= 0.05) {
          final sube = pct > 0;
          final txtPct = '${sube ? '▲ +' : '▼ '}${pct.toStringAsFixed(1).replaceAll('.', ',')}%';
          pastillaDelta = Sello(txtPct, sube ? tonoVerde : tonoRojo);
        }
      }
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5.5),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: pal.borde),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  etiqueta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.tinta),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                _fmtUsd(antes),
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, decoration: TextDecoration.lineThrough, color: pal.gris),
              ),
              Text(' → ', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: pal.gris)),
              Text(_fmtUsd(despues), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.tinta)),
              if (pastillaDelta != null) ...[
                const SizedBox(width: 5),
                pastillaDelta,
              ],
            ],
          ),
          if (efAntes != null || efDespues != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                '${efModo.isEmpty ? 'Con dif.' : efModo}: ${_fmtUsd(efAntes)} → ${_fmtUsd(efDespues)}',
                textAlign: TextAlign.right,
                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: pal.gris),
              ),
            ),
        ],
      ),
    );
  }
}

String _fmtUsd(double? v) {
  if (v == null) return '—';
  final fijo = v.toStringAsFixed(2);
  final partes = fijo.split('.');
  final miles = partes[0].replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+(?!\d))'), (m) => '${m[1]}.');
  return '\$ $miles,${partes[1]}';
}

Future<void> _abrirHojaLote(BuildContext context, Api api, int loteId, String titulo, String canalLabel) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: pal.tarjeta,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    builder: (_) => _HojaProductosLote(api: api, loteId: loteId, titulo: titulo, canalLabel: canalLabel),
  );
}

class _HojaProductosLote extends StatefulWidget {
  const _HojaProductosLote({required this.api, required this.loteId, required this.titulo, required this.canalLabel});

  final Api api;
  final int loteId;
  final String titulo;
  final String canalLabel;

  @override
  State<_HojaProductosLote> createState() => _HojaProductosLoteState();
}

class _HojaProductosLoteState extends State<_HojaProductosLote> {
  final _buscador = TextEditingController();
  Timer? _debounce;
  bool _cargando = true;
  String? _error;
  List<Map<String, dynamic>> _items = const [];
  int _pagina = 1;
  int _totalPaginas = 1;
  int _total = 0;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _buscador.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final r = exigirExito(
        await widget.api.get(
          'ajax/precio_producto',
          query: {
            'lote': '${widget.loteId}',
            'q': _buscador.text.trim(),
            'pagina': '$_pagina',
            'por_pagina': '40',
          },
        ),
      );
      if (!mounted) return;
      setState(() {
        _items = aListaDeMapas(r['items']);
        _pagina = aInt(r['pagina']) > 0 ? aInt(r['pagina']) : 1;
        _totalPaginas = aInt(r['total_paginas']) > 0 ? aInt(r['total_paginas']) : 1;
        _total = aInt(r['total']);
        _cargando = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _cargando = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final enc = widget.canalLabel.isEmpty ? widget.titulo : '${widget.titulo} · ${widget.canalLabel}';
    return FractionallySizedBox(
      heightFactor: 0.88,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 12, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(enc, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.tinta)),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close, color: pal.tinta),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: TextField(
              controller: _buscador,
              onChanged: (_) {
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 260), () {
                  _pagina = 1;
                  _cargar();
                });
              },
              decoration: InputDecoration(
                hintText: 'Buscar por nombre, marca o código SKU…',
                prefixIcon: const Icon(Icons.search, size: 20),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ),
          Divider(height: 1, color: pal.borde),
          Expanded(
            child: _cargando
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: tonoRojo.letra))))
                    : _items.isEmpty
                        ? Center(child: Text('Ningún producto coincide con la búsqueda.', style: TextStyle(color: pal.gris)))
                        : ListView.separated(
                            padding: const EdgeInsets.all(14),
                            itemCount: _items.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 8),
                            itemBuilder: (_, i) => _ItemProductoPrecio(item: _items[i], destacado: false),
                          ),
          ),
          Divider(height: 1, color: pal.borde),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Página $_pagina de $_totalPaginas · $_total productos',
                    style: TextStyle(fontSize: 12, color: pal.gris),
                  ),
                ),
                TextButton(
                  onPressed: _pagina > 1
                      ? () {
                          _pagina--;
                          _cargar();
                        }
                      : null,
                  child: const Text('← Anterior'),
                ),
                TextButton(
                  onPressed: _pagina < _totalPaginas
                      ? () {
                          _pagina++;
                          _cargar();
                        }
                      : null,
                  child: const Text('Siguiente →'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
