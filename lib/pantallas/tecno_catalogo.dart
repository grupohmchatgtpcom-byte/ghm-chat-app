import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../api/api.dart';
import '../config.dart';
import '../modelos/tecno_panel.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/foto_producto.dart';
import '../ui/selector_buscable.dart';
import '../ui/tecno_ui.dart';

/// Catálogo exclusivo TECNOGHM con comisiones del vendedor y «Modo cliente» para ocultarlas al compartir.
class TecnoCatalogoPantalla extends StatefulWidget {
  const TecnoCatalogoPantalla({
    super.key,
    required this.api,
    this.conversacionId,
    this.alPublicar,
  });

  final Api api;
  final int? conversacionId;
  final VoidCallback? alPublicar;

  @override
  State<TecnoCatalogoPantalla> createState() => _TecnoCatalogoPantallaState();
}

class _TecnoCatalogoPantallaState extends State<TecnoCatalogoPantalla> {
  final _busqueda = TextEditingController();
  String _categoriaId = '';
  String _marcaId = '';
  String _stock = 'con_stock';
  String _orden = 'nombre';
  String _precio = 'pm6';
  bool _soloComision = false;
  bool _modoCliente = false;
  int _pagina = 1;
  bool _cargando = true;
  bool _marcandoTodos = false;
  bool _publicando = false;
  String? _error;
  TecnoCatalogoData? _datos;
  final Map<int, TecnoProductoCatalogo> _seleccion = {};

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _busqueda.dispose();
    super.dispose();
  }

  Future<void> _cargar({bool resetPag = false}) async {
    if (resetPag) _pagina = 1;
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final q = <String, String>{
        if (_busqueda.text.trim().isNotEmpty) 'q': _busqueda.text.trim(),
        if (_categoriaId.isNotEmpty) 'categoria_id': _categoriaId,
        if (_marcaId.isNotEmpty) 'marca_id': _marcaId,
        'stock': _stock,
        'orden': _orden,
        if (_soloComision && !_modoCliente) 'solo_comision': '1',
        'pagina': '$_pagina',
        'por_pagina': '24',
      };
      final r = await widget.api.get('/tecno/catalogo', query: q);
      if (!mounted) return;
      final cat = TecnoCatalogoData.fromJson(r);
      setState(() {
        _datos = cat;
        if (cat.preciosMeta.isNotEmpty && !cat.preciosMeta.any((m) => aTexto(m['clave']) == _precio)) {
          _precio = aTexto(cat.preciosMeta.first['clave']);
        }
        _cargando = false;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.mensaje;
        _cargando = false;
      });
    }
  }

  String _textoCliente() {
    final buf = StringBuffer('⚡ *Catálogo TECNOGHM*\n\n');
    for (final p in _seleccion.values) {
      TecnoPrecioCatalogo? pr;
      for (final x in p.precios) {
        if (x.clave == _precio) {
          pr = x;
          break;
        }
      }
      pr ??= p.precios.isNotEmpty ? p.precios.first : null;
      final precioTxt = pr?.precio != null ? '${tecnoUsd(pr!.precio!)} (${pr.etiqueta})' : 'Consultar';
      final stockTxt = p.stock > 0 ? 'Disp: ${tecnoNum(p.stock)}' : 'Agotado';
      buf.writeln('• ${p.nombre}${p.sku.isNotEmpty ? ' [${p.sku}]' : ''} — $precioTxt · $stockTxt');
    }
    return buf.toString().trim();
  }

  Future<void> _enviarAlChat() async {
    final convId = widget.conversacionId ?? 0;
    if (convId <= 0 || _seleccion.isEmpty) return;
    setState(() => _publicando = true);
    try {
      await widget.api.post('/tecno/catalogo/publicar', {
        'conversacion_id': '$convId',
        'variation_ids': _seleccion.keys.join(','),
        'precio': _precio,
      });
      if (!mounted) return;
      setState(() {
        _publicando = false;
        _seleccion.clear();
      });
      widget.alPublicar?.call();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Catálogo enviado al chat (sin comisiones).')),
      );
      if (mounted) Navigator.of(context).pop(true);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _publicando = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.mensaje)));
    }
  }

  void _abrirPdfSeleccion({bool soloSeleccion = false}) {
    final qp = <String, String>{
      'precio': _precio,
      if (soloSeleccion && _seleccion.isNotEmpty) ...{
        'variation_ids': _seleccion.keys.join(','),
        'stock': 'todos',
      } else ...{
        if (_busqueda.text.trim().isNotEmpty) 'q': _busqueda.text.trim(),
        if (_categoriaId.isNotEmpty) 'categoria_id': _categoriaId,
        if (_marcaId.isNotEmpty) 'marca_id': _marcaId,
        'stock': _stock,
        'orden': _orden,
      },
    };
    final uri = Uri.parse('$apiBase/tecno/catalogo/pdf').replace(queryParameters: qp);
    descargarPdfTecno(
      context,
      api: widget.api,
      url: uri.toString(),
      nombreArchivo: 'Catalogo_TECNOGHM.pdf',
      compartir: true,
    );
  }

  Future<void> _alternarMarcarTodos(TecnoCatalogoData cat) async {
    final total = cat.total > 0 ? cat.total : cat.productos.length;
    final todosVis = cat.productos.isNotEmpty && cat.productos.every((p) => _seleccion.containsKey(p.id));
    final todosMarcados = total > 0 && _seleccion.length >= total && todosVis;
    if (todosMarcados) {
      setState(_seleccion.clear);
      return;
    }
    if (total <= cat.productos.length) {
      setState(() {
        for (final p in cat.productos) {
          _seleccion[p.id] = p;
        }
      });
      if (_seleccion.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${_seleccion.length} producto(s) seleccionados')),
        );
      }
      return;
    }
    setState(() => _marcandoTodos = true);
    try {
      final q = <String, String>{
        if (_busqueda.text.trim().isNotEmpty) 'q': _busqueda.text.trim(),
        if (_categoriaId.isNotEmpty) 'categoria_id': _categoriaId,
        if (_marcaId.isNotEmpty) 'marca_id': _marcaId,
        'stock': _stock,
        'orden': _orden,
        if (_soloComision && !_modoCliente) 'solo_comision': '1',
        'por_pagina': '0',
      };
      final r = await widget.api.get('/tecno/catalogo', query: q);
      if (!mounted) return;
      final todos = TecnoCatalogoData.fromJson(r).productos;
      setState(() {
        for (final p in todos) {
          _seleccion[p.id] = p;
        }
        _marcandoTodos = false;
      });
      if (_seleccion.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${_seleccion.length} producto(s) seleccionados')),
        );
      }
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _marcandoTodos = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.mensaje)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cat = _datos;
    final prods = cat?.productos ?? const <TecnoProductoCatalogo>[];
    final metas = cat?.preciosMeta ?? const <Map<String, dynamic>>[];

    return Scaffold(
      backgroundColor: pal.fondo,
      appBar: AppBar(
        backgroundColor: pal.pantalla(pal.superficie),
        foregroundColor: pal.tinta,
        title: Text(cat?.ubicacionNombre.isNotEmpty == true ? 'Catálogo · ${cat!.ubicacionNombre}' : 'Catálogo TECNOGHM'),
        actions: [
          IconButton(
            tooltip: 'PDF Catálogo (sin comisiones)',
            icon: const Icon(Icons.picture_as_pdf_outlined),
            onPressed: () => _abrirPdfSeleccion(soloSeleccion: false),
          ),
          IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: _cargando ? null : _cargar),
        ],
      ),
      bottomNavigationBar: _seleccion.isEmpty
          ? null
          : SafeArea(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                color: tecnoPizarra,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${_seleccion.length} selec.',
                      style: const TextStyle(color: tecnoAmarillo, fontWeight: FontWeight.w800),
                    ),
                    OutlinedButton(
                      onPressed: () => SharePlus.instance.share(ShareParams(text: _textoCliente())),
                      style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white24)),
                      child: const Text('WhatsApp'),
                    ),
                    OutlinedButton(
                      onPressed: () => _abrirPdfSeleccion(soloSeleccion: true),
                      style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white24)),
                      child: const Text('PDF'),
                    ),
                    if ((widget.conversacionId ?? 0) > 0)
                      FilledButton(
                        onPressed: _publicando ? null : _enviarAlChat,
                        style: FilledButton.styleFrom(backgroundColor: tecnoAmarillo, foregroundColor: tecnoOscuro),
                        child: Text(_publicando ? 'Enviando…' : 'Enviar al chat'),
                      ),
                    IconButton(
                      tooltip: 'Limpiar selección',
                      icon: const Icon(Icons.close, color: Colors.white70),
                      onPressed: () => setState(_seleccion.clear),
                    ),
                  ],
                ),
              ),
            ),
      body: Column(
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            decoration: BoxDecoration(
              color: pal.superficie,
              border: Border(bottom: BorderSide(color: pal.borde)),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _busqueda,
                        textInputAction: TextInputAction.search,
                        onSubmitted: (_) => _cargar(resetPag: true),
                        decoration: InputDecoration(
                          hintText: 'Buscar producto, SKU o modelo…',
                          isDense: true,
                          prefixIcon: const Icon(Icons.search, size: 20),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(11)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      key: const Key('chip_modo_cliente'),
                      label: const Text('Modo cliente'),
                      selected: _modoCliente,
                      selectedColor: tecnoDoradoSuave,
                      onSelected: (v) {
                        setState(() {
                          _modoCliente = v;
                          if (v && _orden == 'comision_desc') _orden = 'nombre';
                        });
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    SelectorBuscable<String>(
                      llave: const Key('s2_tecno_stock'),
                      compacto: true,
                      tituloHoja: 'Filtrar stock',
                      placeholderBusqueda: 'Buscar estado…',
                      valor: _stock,
                      opciones: const [
                        ('con_stock', 'Con stock'),
                        ('todos', 'Todos'),
                        ('sin_stock', 'Sin stock'),
                      ],
                      alElegir: (v) {
                        setState(() => _stock = v);
                        _cargar(resetPag: true);
                      },
                    ),
                    SelectorBuscable<String>(
                      llave: const Key('s2_tecno_orden'),
                      compacto: true,
                      tituloHoja: 'Ordenar catálogo',
                      placeholderBusqueda: 'Buscar orden…',
                      valor: _orden,
                      opciones: [
                        ('nombre', 'Nombre A–Z'),
                        ('stock_desc', 'Mayor stock'),
                        if (!_modoCliente) ('comision_desc', 'Mayor comisión'),
                        ('precio_asc', 'Menor precio'),
                        ('precio_desc', 'Mayor precio'),
                      ],
                      alElegir: (v) {
                        setState(() => _orden = v);
                        _cargar(resetPag: true);
                      },
                    ),
                    if (metas.isNotEmpty)
                      SelectorBuscable<String>(
                        llave: const Key('s2_tecno_precio'),
                        compacto: true,
                        tituloHoja: 'Lista de precio para compartir',
                        placeholderBusqueda: 'Buscar precio…',
                        valor: metas.any((m) => aTexto(m['clave']) == _precio) ? _precio : aTexto(metas.first['clave']),
                        opciones: metas.map((m) => (aTexto(m['clave']), 'Compartir: ${aTexto(m['etiqueta'])}')).toList(),
                        alElegir: (v) => setState(() => _precio = v),
                      ),
                    if (cat != null && cat.categorias.isNotEmpty)
                      SelectorBuscable<String>(
                        llave: const Key('s2_tecno_categoria'),
                        compacto: true,
                        tituloHoja: 'Categoría',
                        placeholderBusqueda: 'Buscar categoría…',
                        valor: _categoriaId,
                        opciones: [
                          ('', 'Todas las categorías'),
                          ...cat.categorias.map((c) => ('${aInt(c['id'])}', aTexto(c['nombre']))),
                        ],
                        alElegir: (v) {
                          setState(() => _categoriaId = v);
                          _cargar(resetPag: true);
                        },
                      ),
                    if (cat != null && cat.marcas.isNotEmpty)
                      SelectorBuscable<String>(
                        llave: const Key('s2_tecno_marca'),
                        compacto: true,
                        tituloHoja: 'Marca',
                        placeholderBusqueda: 'Buscar marca…',
                        valor: _marcaId,
                        opciones: [
                          ('', 'Todas las marcas'),
                          ...cat.marcas.map((m) => ('${aInt(m['id'])}', aTexto(m['nombre']))),
                        ],
                        alElegir: (v) {
                          setState(() => _marcaId = v);
                          _cargar(resetPag: true);
                        },
                      ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (!_modoCliente)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Checkbox(
                            value: _soloComision,
                            visualDensity: VisualDensity.compact,
                            activeColor: tecnoOscuro,
                            checkColor: tecnoAmarillo,
                            onChanged: (v) {
                              setState(() => _soloComision = v ?? false);
                              _cargar(resetPag: true);
                            },
                          ),
                          const Text('Solo con comisión', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                        ],
                      ),
                    if (cat != null && (cat.total > 0 || prods.isNotEmpty))
                      TextButton.icon(
                        key: const Key('btn_marcar_todos_tecno'),
                        onPressed: _marcandoTodos ? null : () => _alternarMarcarTodos(cat),
                        icon: Icon(
                          prods.isNotEmpty && _seleccion.length >= (cat.total > 0 ? cat.total : prods.length)
                              ? Icons.check_box_rounded
                              : Icons.check_box_outline_blank_rounded,
                          size: 18,
                          color: tecnoDorado,
                        ),
                        label: Text(
                          _marcandoTodos
                              ? 'Marcando todos…'
                              : (prods.isNotEmpty && _seleccion.length >= (cat.total > 0 ? cat.total : prods.length)
                                  ? 'Desmarcar todos (${cat.total > 0 ? cat.total : prods.length})'
                                  : 'Marcar todos (${cat.total > 0 ? cat.total : prods.length})'),
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: tecnoDoradoTexto),
                        ),
                      ),
                    if (!_modoCliente && cat?.tasaBcv != null)
                      Text('BCV ${tecnoBs(cat!.tasaBcv!)}', style: TextStyle(fontSize: 11.5, color: pal.gris, fontWeight: FontWeight.w700)),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: _cargando
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, style: TextStyle(color: pal.oscuro(const Color(0xFFB91C1C))))))
                    : prods.isEmpty
                        ? Center(child: Text('Sin productos con esos filtros.', style: TextStyle(color: pal.gris)))
                        : RefreshIndicator(
                            onRefresh: _cargar,
                            child: ListView.builder(
                              padding: const EdgeInsets.all(12),
                              itemCount: prods.length + ((cat?.ultima ?? 1) > 1 ? 1 : 0),
                              itemBuilder: (_, i) {
                                if (i >= prods.length) {
                                  return Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 12),
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        OutlinedButton(
                                          onPressed: _pagina <= 1
                                              ? null
                                              : () {
                                                  _pagina--;
                                                  _cargar();
                                                },
                                          child: const Text('Anterior'),
                                        ),
                                        Padding(
                                          padding: const EdgeInsets.symmetric(horizontal: 12),
                                          child: Text('Pág. ${cat!.pagina}/${cat.ultima}'),
                                        ),
                                        OutlinedButton(
                                          onPressed: _pagina >= cat.ultima
                                              ? null
                                              : () {
                                                  _pagina++;
                                                  _cargar();
                                                },
                                          child: const Text('Siguiente'),
                                        ),
                                      ],
                                    ),
                                  );
                                }
                                final p = prods[i];
                                final selec = _seleccion.containsKey(p.id);
                                return Card(
                                  margin: const EdgeInsets.only(bottom: 10),
                                  color: pal.superficie,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(15),
                                    side: BorderSide(color: selec ? tecnoDorado : pal.borde, width: selec ? 1.6 : 1),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            FotoProducto(p.imagen ?? '', lado: 56, nombre: p.nombre, cabeceras: widget.api.cabeceras),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.start,
                                                children: [
                                                  Text(p.nombre, style: TextStyle(fontWeight: FontWeight.w800, color: pal.tinta)),
                                                  if (p.sku.isNotEmpty || p.marca.isNotEmpty)
                                                    Text(
                                                      '${p.sku.isNotEmpty ? 'SKU: ${p.sku}' : ''}${p.marca.isNotEmpty ? ' · ${p.marca}' : ''}',
                                                      style: TextStyle(fontSize: 11.5, color: pal.gris),
                                                    ),
                                                  const SizedBox(height: 5),
                                                  Wrap(
                                                    spacing: 6,
                                                    runSpacing: 4,
                                                    children: [
                                                      TecnoBadge(
                                                        texto: p.stock > 0 ? '${tecnoNum(p.stock)} disp.' : 'Agotado',
                                                        fondo: p.stock > 0 ? const Color(0xFFDCFCE7) : const Color(0xFFFEE2E2),
                                                        colorTexto: p.stock > 0 ? const Color(0xFF166534) : const Color(0xFF991B1B),
                                                      ),
                                                      if (!_modoCliente && p.tieneComision)
                                                        TecnoBadge(
                                                          texto: 'Hasta ${tecnoUsd(p.comisionMaxUsd)} com.',
                                                          fondo: tecnoDoradoSuave,
                                                          colorTexto: tecnoDoradoTexto,
                                                        ),
                                                    ],
                                                  ),
                                                ],
                                              ),
                                            ),
                                            Checkbox(
                                              value: selec,
                                              activeColor: tecnoOscuro,
                                              checkColor: tecnoAmarillo,
                                              onChanged: (v) {
                                                setState(() {
                                                  if (v == true) {
                                                    _seleccion[p.id] = p;
                                                  } else {
                                                    _seleccion.remove(p.id);
                                                  }
                                                });
                                              },
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                          decoration: BoxDecoration(
                                            color: pal.claro(const Color(0xFFF8FAFC)),
                                            borderRadius: BorderRadius.circular(10),
                                          ),
                                          child: Column(
                                            children: p.precios
                                                .map(
                                                  (pr) => Padding(
                                                    padding: const EdgeInsets.symmetric(vertical: 2),
                                                    child: Row(
                                                      children: [
                                                        Expanded(child: Text(pr.etiqueta, style: TextStyle(fontSize: 12.5, color: pal.gris))),
                                                        Text(
                                                          pr.precio != null ? tecnoUsd(pr.precio!) : 'N/D',
                                                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                                                        ),
                                                        if (!_modoCliente && pr.comisionUsd > 0) ...[
                                                          const SizedBox(width: 6),
                                                          TecnoBadge(
                                                            texto: '+${tecnoUsd(pr.comisionUsd)} (${tecnoNum(pr.comisionPct)}%)',
                                                            fondo: tecnoDoradoSuave,
                                                            colorTexto: tecnoDoradoTexto,
                                                          ),
                                                        ],
                                                      ],
                                                    ),
                                                  ),
                                                )
                                                .toList(),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
          ),
        ],
      ),
    );
  }
}
