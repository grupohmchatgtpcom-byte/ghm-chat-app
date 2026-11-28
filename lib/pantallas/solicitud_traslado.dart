import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../api/api.dart';
import '../estado/app_estado.dart';
import '../estado/solicitud_traslado_estado.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/ficha_comun.dart';
import '../ui/foto_producto.dart';
import '../ui/traslado_comun.dart';

const _tabular = [FontFeature.tabularFigures()];

Future<String?> abrirSolicitudTraslado(BuildContext context, {required Api api, int convId = 0}) {
  final app = context.read<AppEstado?>();
  return Navigator.of(context).push<String>(MaterialPageRoute<String>(
    builder: (_) => SolicitudTrasladoPantalla(
      estado: SolicitudTrasladoEstado(api, local: app?.local, miId: app?.arranque?.usuarioId ?? 0, convId: convId),
    ),
  ));
}

class SolicitudTrasladoPantalla extends StatefulWidget {
  const SolicitudTrasladoPantalla({super.key, required this.estado});

  final SolicitudTrasladoEstado estado;

  @override
  State<SolicitudTrasladoPantalla> createState() => _SolicitudTrasladoPantallaState();
}

class _SolicitudTrasladoPantallaState extends State<SolicitudTrasladoPantalla> {
  late final SolicitudTrasladoEstado _e = widget.estado;
  final _sedeCtrl = TextEditingController();
  final _buscarCtrl = TextEditingController();
  final _notasCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();

  @override
  void initState() {
    super.initState();
    _e.addListener(_onUpdate);
    _cargarInicial();
  }

  @override
  void dispose() {
    _e.removeListener(_onUpdate);
    _e.cerrar();
    _sedeCtrl.dispose();
    _buscarCtrl.dispose();
    _notasCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _onUpdate() {
    if (mounted) setState(() {});
  }

  Future<void> _cargarInicial() async {
    final b = await _e.leerBorrador();
    if (!mounted) return;
    if (b != null) {
      final seguir = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: const Text('Borrador guardado'),
          content: const Text('Tienes una solicitud de traslado sin enviar. ¿Quieres retomarla?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Empezar nueva')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: cianTraslado),
              onPressed: () => Navigator.pop(d, true),
              child: const Text('Retomar'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      if (seguir == true) {
        _e.restaurar(b);
        _notasCtrl.text = _e.notas;
      } else {
        await _e.descartarBorrador();
      }
    }
    await _e.abrir();
  }

  void _aviso(String txt, {bool mal = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(txt),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 84),
        backgroundColor: mal ? const Color(0xFF991B1B) : null,
      ));
  }

  Future<void> _siguiente() async {
    FocusScope.of(context).unfocus();
    if (_e.paso == 4) {
      final err = await _e.enviar();
      if (!mounted) return;
      if (err != null) {
        HapticFeedback.mediumImpact();
        _aviso(err, mal: true);
      } else {
        HapticFeedback.lightImpact();
      }
      return;
    }
    final err = _e.siguiente();
    if (err != null) {
      HapticFeedback.mediumImpact();
      _aviso(err, mal: true);
    } else {
      HapticFeedback.selectionClick();
      _sedeCtrl.clear();
      if (_scrollCtrl.hasClients) _scrollCtrl.jumpTo(0);
    }
  }

  void _irAPaso(int n) {
    FocusScope.of(context).unfocus();
    final err = _e.irAPaso(n);
    if (err != null) {
      HapticFeedback.mediumImpact();
      _aviso(err, mal: true);
      return;
    }
    HapticFeedback.selectionClick();
    _sedeCtrl.clear();
    if (_scrollCtrl.hasClients) _scrollCtrl.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final env = _e.enviada;
    return PopScope(
      canPop: env != null || _e.paso <= 1,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_e.enviando) _irAPaso(_e.paso - 1);
      },
      child: Scaffold(
        backgroundColor: pal.pantalla(pal.superficie),
        appBar: AppBar(
          backgroundColor: pal.tarjeta,
          title: const Text('Solicitud de traslado'),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () {
              if (env != null || _e.paso <= 1) {
                Navigator.of(context).pop(env != null ? aTexto(env['msg']) : null);
              } else {
                _irAPaso(_e.paso - 1);
              }
            },
          ),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(62),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
              child: LineaDePasos(
                paso: env != null ? 4 : _e.paso,
                denegado: false,
                etiquetas: pasosSolicitudTraslado,
                colorActivo: cianTraslado,
              ),
            ),
          ),
        ),
        body: _e.cargando
            ? const CargandoFicha()
            : _e.error != null && _e.inicio == null
                ? CargandoFicha(error: _e.error, alReintentar: _e.abrir)
                : env != null
                    ? _VistaExito(enviada: env, alVolver: () => Navigator.of(context).pop(aTexto(env['msg'])))
                    : Column(
                        children: [
                          if (_e.paso < 4) _BoletoRuta(e: _e, alIr: _irAPaso),
                          Expanded(
                            child: ListView(
                              controller: _scrollCtrl,
                              padding: const EdgeInsets.fromLTRB(14, 12, 14, 100),
                              children: [
                                if (_e.paso == 1)
                                  _PasoSeleccionSede(
                                    e: _e,
                                    esOrigen: true,
                                    sedeCtrl: _sedeCtrl,
                                    alElegir: (id) {
                                      HapticFeedback.selectionClick();
                                      _e.elegirOrigen(id);
                                      _irAPaso(2);
                                    },
                                  ),
                                if (_e.paso == 2)
                                  _PasoSeleccionSede(
                                    e: _e,
                                    esOrigen: false,
                                    sedeCtrl: _sedeCtrl,
                                    alElegir: (id) {
                                      HapticFeedback.selectionClick();
                                      if (_e.destinoId == id) {
                                        _irAPaso(3);
                                      } else {
                                        _e.elegirDestino(id);
                                      }
                                    },
                                  ),
                                if (_e.paso == 3)
                                  _PasoProductos(
                                    e: _e,
                                    buscarCtrl: _buscarCtrl,
                                    alAvisar: (m, {mal = false}) => _aviso(m, mal: mal),
                                  ),
                                if (_e.paso == 4) _PasoRevisar(e: _e, notasCtrl: _notasCtrl),
                              ],
                            ),
                          ),
                        ],
                      ),
        bottomNavigationBar: _e.inicio == null || env != null
            ? null
            : SafeArea(
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                  decoration: BoxDecoration(color: pal.tarjeta, border: Border(top: BorderSide(color: pal.borde))),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              switch (_e.paso) {
                                1 => 'PASO 1 DE 4 · ORIGEN',
                                2 => 'PASO 2 DE 4 · DESTINO',
                                _ => '${_e.carrito.length} PROD · ${_e.cantidadTraslados} TRASLADO(S)',
                              },
                              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: pal.gris),
                            ),
                            Text(
                              switch (_e.paso) {
                                1 => _e.origenNombre.isEmpty ? 'Toca de dónde sale' : 'Sale: ${_e.origenNombre}',
                                2 => '${_e.origenNombre} → ${_e.destinoNombre.isEmpty ? 'elige destino' : _e.destinoNombre}',
                                _ => '\$ ${_e.totalGeneral.toStringAsFixed(2)}',
                              },
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: _tabular),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: cianTraslado, minimumSize: const Size(146, 48)),
                        onPressed: _e.enviando ? null : _siguiente,
                        child: _e.enviando
                            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white))
                            : Text(switch (_e.paso) { 1 => 'Destino →', 2 => 'Productos →', 3 => 'Revisar →', _ => 'Enviar ✓' },
                                style: const TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}

class _BoletoRuta extends StatelessWidget {
  const _BoletoRuta({required this.e, required this.alIr});
  final SolicitudTrasladoEstado e;
  final void Function(int paso) alIr;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      decoration: BoxDecoration(color: pal.tarjeta, border: Border(bottom: BorderSide(color: pal.borde))),
      child: Row(
        children: [
          Expanded(
            child: _SlotRuta(
              etiqueta: '📤 SALE DE',
              valor: e.origenNombre.isEmpty ? 'Elige origen' : e.origenNombre,
              activo: e.paso == 1,
              listo: e.origenId > 0,
              alTocar: () => alIr(1),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5),
            child: IconButton(
              onPressed: e.puedeIntercambiar
                  ? () {
                      HapticFeedback.selectionClick();
                      e.intercambiarRuta();
                    }
                  : null,
              icon: const Icon(Icons.swap_horiz_rounded, size: 20),
              tooltip: 'Invertir origen y destino',
              style: IconButton.styleFrom(
                backgroundColor: pal.claro(const Color(0xFFF1F5F9)),
                foregroundColor: cianTraslado,
                minimumSize: const Size(36, 36),
                padding: EdgeInsets.zero,
              ),
            ),
          ),
          Expanded(
            child: _SlotRuta(
              etiqueta: '📥 LLEGA A',
              valor: e.destinoNombre.isEmpty ? (e.origenId > 0 ? 'Elige destino' : 'Luego eliges') : e.destinoNombre,
              activo: e.paso == 2,
              listo: e.destinoId > 0,
              alTocar: e.origenId > 0 ? () => alIr(2) : null,
            ),
          ),
        ],
      ),
    );
  }
}

class _SlotRuta extends StatelessWidget {
  const _SlotRuta({
    required this.etiqueta,
    required this.valor,
    required this.activo,
    required this.listo,
    required this.alTocar,
  });

  final String etiqueta;
  final String valor;
  final bool activo;
  final bool listo;
  final VoidCallback? alTocar;

  @override
  Widget build(BuildContext context) {
    final bg = activo ? pal.claro(const Color(0xFFECFEFF)) : (listo ? pal.tarjeta : pal.claro(const Color(0xFFF8FAFC)));
    final bd = activo ? cianTraslado : (listo ? pal.gris2 : pal.borde);
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        onTap: alTocar,
        borderRadius: BorderRadius.circular(11),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: bd, width: activo ? 1.8 : 1.2),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(etiqueta, style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: activo ? pal.oscuro(cianTraslado) : pal.gris)),
              const SizedBox(height: 1),
              Text(
                valor,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, fontWeight: listo ? FontWeight.w800 : FontWeight.w600, color: listo ? pal.tinta : pal.gris),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PasoSeleccionSede extends StatelessWidget {
  const _PasoSeleccionSede({
    required this.e,
    required this.esOrigen,
    required this.sedeCtrl,
    required this.alElegir,
  });

  final SolicitudTrasladoEstado e;
  final bool esOrigen;
  final TextEditingController sedeCtrl;
  final void Function(int id) alElegir;

  @override
  Widget build(BuildContext context) {
    final lista = esOrigen ? e.origenes : e.destinosDisponibles;
    final selId = esOrigen ? e.origenId : e.destinoId;
    final q = e.sedeQ.trim().toLowerCase();
    final nBultos = lista.where((x) => aBool(x['por_bulto'])).length;
    final nUnd = lista.length - nBultos;

    final filtradas = lista.where((it) {
      final porBulto = aBool(it['por_bulto']);
      if (e.sedeFiltro == 'bultos' && !porBulto) return false;
      if (e.sedeFiltro == 'unidades' && porBulto) return false;
      if (q.isNotEmpty && !aTexto(it['nombre']).toLowerCase().contains(q)) return false;
      return true;
    }).toList();

    final bultos = filtradas.where((x) => aBool(x['por_bulto'])).toList();
    final unidades = filtradas.where((x) => !aBool(x['por_bulto'])).toList();
    final mostrarGrupos = e.sedeFiltro == 'all' && q.isEmpty && bultos.isNotEmpty && unidades.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          esOrigen ? '¿De dónde sale la mercancía?' : '¿A dónde llega desde ${e.origenNombre}?',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.tinta),
        ),
        const SizedBox(height: 3),
        Text(
          esOrigen
              ? 'Toca el almacén o tienda que enviará. Podrás sumar otros orígenes al elegir productos.'
              : 'Toca la tienda o almacén que recibirá la mercancía.',
          style: TextStyle(fontSize: 12.5, color: pal.gris),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: sedeCtrl,
          onChanged: (v) => e.actualizarFiltroSede(query: v),
          decoration: InputDecoration(
            hintText: 'Buscar almacén o tienda…',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: e.sedeQ.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () {
                      sedeCtrl.clear();
                      e.actualizarFiltroSede(query: '');
                    },
                  ),
            isDense: true,
            filled: true,
            fillColor: pal.tarjeta,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
          ),
        ),
        if (nBultos > 0 && nUnd > 0) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              ChoiceChip(
                label: Text('Todas (${lista.length})'),
                selected: e.sedeFiltro == 'all',
                onSelected: (_) => e.actualizarFiltroSede(filtro: 'all'),
              ),
              ChoiceChip(
                label: Text('Almacenes ($nBultos)'),
                selected: e.sedeFiltro == 'bultos',
                onSelected: (_) => e.actualizarFiltroSede(filtro: 'bultos'),
              ),
              ChoiceChip(
                label: Text('Tiendas ($nUnd)'),
                selected: e.sedeFiltro == 'unidades',
                onSelected: (_) => e.actualizarFiltroSede(filtro: 'unidades'),
              ),
            ],
          ),
        ],
        const SizedBox(height: 10),
        if (filtradas.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Text('Ninguna sede coincide con «${e.sedeQ}».', style: TextStyle(color: pal.gris)),
          )
        else if (mostrarGrupos) ...[
          Text('ALMACENES · POR BULTOS (${bultos.length})', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: pal.gris)),
          const SizedBox(height: 6),
          for (final item in bultos)
            _OpcionRadio(
              titulo: aTexto(item['nombre']),
              subtitulo: esOrigen ? 'Despacha por bultos o sueltas' : 'Recibe por bultos',
              etiqueta: 'Bultos',
              seleccionada: aInt(item['id']) == selId,
              alTocar: () => alElegir(aInt(item['id'])),
            ),
          const SizedBox(height: 8),
          Text('TIENDAS Y SEDES · UNIDADES (${unidades.length})', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: pal.gris)),
          const SizedBox(height: 6),
          for (final item in unidades)
            _OpcionRadio(
              titulo: aTexto(item['nombre']),
              subtitulo: esOrigen ? 'Despacha por unidades' : 'Recibe por unidades',
              etiqueta: 'Unidades',
              seleccionada: aInt(item['id']) == selId,
              alTocar: () => alElegir(aInt(item['id'])),
            ),
        ] else
          for (final item in filtradas)
            _OpcionRadio(
              titulo: aTexto(item['nombre']),
              subtitulo: esOrigen
                  ? (aBool(item['por_bulto']) ? 'Despacha por bultos o sueltas' : 'Despacha por unidades')
                  : (aBool(item['por_bulto']) ? 'Recibe por bultos' : 'Recibe por unidades'),
              etiqueta: aBool(item['por_bulto']) ? 'Bultos' : 'Unidades',
              seleccionada: aInt(item['id']) == selId,
              alTocar: () => alElegir(aInt(item['id'])),
            ),
      ],
    );
  }
}

class _OpcionRadio extends StatelessWidget {
  const _OpcionRadio({
    required this.titulo,
    required this.subtitulo,
    required this.etiqueta,
    required this.seleccionada,
    required this.alTocar,
  });
  final String titulo;
  final String subtitulo;
  final String etiqueta;
  final bool seleccionada;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Material(
        color: seleccionada ? pal.claro(const Color(0xFFECFEFF)) : pal.tarjeta,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: alTocar,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: seleccionada ? cianTraslado : pal.borde, width: seleccionada ? 1.8 : 1.2),
            ),
            child: Row(
              children: [
                Icon(seleccionada ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                    size: 20, color: seleccionada ? cianTraslado : pal.gris2),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(titulo, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.tinta)),
                      Text(subtitulo, style: TextStyle(fontSize: 11.5, color: pal.gris)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Pastilla(
                  etiqueta,
                  fondo: seleccionada ? const Color(0xFFCFFAFE) : const Color(0xFFF1F5F9),
                  letra: seleccionada ? const Color(0xFF155E75) : const Color(0xFF334155),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PasoProductos extends StatelessWidget {
  const _PasoProductos({required this.e, required this.buscarCtrl, required this.alAvisar});
  final SolicitudTrasladoEstado e;
  final TextEditingController buscarCtrl;
  final void Function(String msg, {bool mal}) alAvisar;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: buscarCtrl,
          onChanged: e.programarBusqueda,
          decoration: InputDecoration(
            hintText: 'Buscar producto o SKU…',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: buscarCtrl.text.isEmpty
                ? null
                : IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () {
                      buscarCtrl.clear();
                      e.buscarProductos('');
                    },
                  ),
            filled: true,
            fillColor: pal.tarjeta,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: pal.borde)),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: const Text('Todos mis almacenes'),
              selected: e.todosOrigenes,
              onSelected: (_) => e.toggleAlcance(true),
            ),
            ChoiceChip(
              label: Text('Solo ${e.origenNombre}'),
              selected: !e.todosOrigenes,
              onSelected: (_) => e.toggleAlcance(false),
            ),
          ],
        ),
        if (e.carrito.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('AGREGADOS (${e.carrito.length})', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: pal.oscuro(cianTraslado))),
          const SizedBox(height: 8),
          for (var i = 0; i < e.carrito.length; i++) _TarjetaLineaCarrito(e: e, index: i, linea: e.carrito[i], alAvisar: alAvisar),
        ],
        const SizedBox(height: 12),
        Text('CATÁLOGO DISPONIBLE', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: pal.gris)),
        const SizedBox(height: 8),
        if (e.buscando)
          const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
        else if (e.resultados.isEmpty)
          Padding(
            padding: const EdgeInsets.all(18),
            child: Text('Sin productos con ese filtro.', style: TextStyle(color: pal.gris)),
          )
        else
          for (final p in e.resultados) _TarjetaResultadoProducto(p: p, e: e, alAvisar: alAvisar),
      ],
    );
  }
}

class _TarjetaLineaCarrito extends StatelessWidget {
  const _TarjetaLineaCarrito({required this.e, required this.index, required this.linea, required this.alAvisar});
  final SolicitudTrasladoEstado e;
  final int index;
  final LineaSolicitudTraslado linea;
  final void Function(String, {bool mal}) alAvisar;

  @override
  Widget build(BuildContext context) {
    final origenesConStock = linea.stockOrigenes.where((o) => aNum(o['disponible']) > 0 || aInt(o['origen_id']) == linea.origenId).toList();
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: pal.claro(const Color(0xFFA5F3FC)), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              FotoProducto(linea.imagen, lado: 44, nombre: linea.producto),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(linea.producto, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w800, color: pal.tinta)),
                    Text('${linea.sku.isNotEmpty ? '${linea.sku} · ' : ''}1×${linea.boxUnits} · \$ ${linea.precioUnitario.toStringAsFixed(2)}',
                        style: TextStyle(fontSize: 12, color: pal.gris, fontFeatures: _tabular)),
                  ],
                ),
              ),
              IconButton(
                icon: Icon(Icons.delete_outline_rounded, color: pal.oscuro(const Color(0xFFB91C1C))),
                onPressed: () {
                  HapticFeedback.selectionClick();
                  e.quitarLinea(index);
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (origenesConStock.isNotEmpty)
            DropdownButtonFormField<int>(
              value: linea.origenId,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: 'Sale de (Origen)',
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
              items: [
                for (final o in origenesConStock)
                  DropdownMenuItem(value: aInt(o['origen_id']), child: Text('${aTexto(o['origen_nombre'])} (${aTexto(o['texto'])})', overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) {
                if (v != null) e.cambiarOrigenLinea(index, v);
              },
            ),
          if (linea.metodosDisponibles.length > 1) ...[
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              value: linea.metodo,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: 'Cómo sale',
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
              items: [
                for (final m in linea.metodosDisponibles)
                  DropdownMenuItem(value: aTexto(m['clave']), child: Text('${aTexto(m['nombre'])} (máx ${aInt(m['max'])})')),
              ],
              onChanged: (v) {
                if (v != null) e.cambiarMetodoLinea(index, v);
              },
            ),
          ],
          if (linea.avisoMetodo.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('⚠️ ${linea.avisoMetodo}', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.oscuro(const Color(0xFFB45309)))),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              Container(
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: pal.borde)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.remove_rounded),
                      onPressed: linea.cantidad <= 1
                          ? null
                          : () {
                              HapticFeedback.selectionClick();
                              e.cambiarCantidadLinea(index, linea.cantidad - 1);
                            },
                    ),
                    Text('${linea.cantidad}', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: _tabular)),
                    IconButton(
                      icon: const Icon(Icons.add_rounded),
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        final av = e.cambiarCantidadLinea(index, linea.cantidad + 1);
                        if (av != null) alAvisar(av, mal: true);
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('Salen ${linea.cantidad} → entran ${linea.entraDestino} ${linea.unidadEntrada}',
                        textAlign: TextAlign.right, style: TextStyle(fontSize: 11.5, color: pal.gris, fontFeatures: _tabular)),
                    Text('\$ ${linea.subtotal.toStringAsFixed(2)}',
                        style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.oscuro(cianTraslado), fontFeatures: _tabular)),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TarjetaResultadoProducto extends StatelessWidget {
  const _TarjetaResultadoProducto({required this.p, required this.e, required this.alAvisar});
  final Map<String, dynamic> p;
  final SolicitudTrasladoEstado e;
  final void Function(String, {bool mal}) alAvisar;

  @override
  Widget build(BuildContext context) {
    final tieneP1 = aBool(p['tiene_p1']);
    final conStock = aBool(p['con_stock']);
    final stocks = aListaDeMapas(p['stock_origenes']);
    final enCart = e.carrito.any((c) => c.variationId == aInt(p['variation_id']));
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(14), border: Border.all(color: pal.borde)),
      child: Row(
        children: [
          FotoProducto(aTexto(p['imagen']), lado: 48, nombre: aTexto(p['producto'])),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(aTexto(p['producto']), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w800, color: pal.tinta)),
                Text(
                  '${aTexto(p['sku']).isNotEmpty ? '${aTexto(p['sku'])} · ' : ''}1×${aInt(p['box_units'])} · ${tieneP1 ? 'P1 \$ ${aNum(p['pd1']).toStringAsFixed(2)}' : 'Sin P1'}',
                  style: TextStyle(fontSize: 11.5, color: tieneP1 ? pal.gris : pal.oscuro(const Color(0xFFB45309)), fontFeatures: _tabular),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    for (final s in stocks)
                      Pastilla(
                        '${aTexto(s['origen_nombre'])}: ${aTexto(s['texto'])}',
                        fondo: aNum(s['disponible']) > 0 ? const Color(0xFFDCFCE7) : const Color(0xFFF1F5F9),
                        letra: aNum(s['disponible']) > 0 ? const Color(0xFF166534) : const Color(0xFF64748B),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: !tieneP1 || !conStock ? pal.borde : (enCart ? pal.claro(const Color(0xFFECFEFF)) : cianTraslado),
              foregroundColor: !tieneP1 || !conStock ? pal.gris : (enCart ? cianTraslado : Colors.white),
              minimumSize: const Size(74, 40),
              padding: const EdgeInsets.symmetric(horizontal: 10),
            ),
            onPressed: !tieneP1 || !conStock
                ? null
                : () {
                    HapticFeedback.selectionClick();
                    final av = e.agregarProducto(p);
                    alAvisar(av ?? (enCart ? 'Sumado 1 más' : 'Agregado'), mal: av != null);
                  },
            child: Text(!tieneP1 ? 'Sin P1' : (!conStock ? 'Agotado' : (enCart ? '+1' : 'Pedir'))),
          ),
        ],
      ),
    );
  }
}

class _PasoRevisar extends StatelessWidget {
  const _PasoRevisar({required this.e, required this.notasCtrl});
  final SolicitudTrasladoEstado e;
  final TextEditingController notasCtrl;

  @override
  Widget build(BuildContext context) {
    final grupos = <int, List<LineaSolicitudTraslado>>{};
    for (final l in e.carrito) {
      grupos.putIfAbsent(l.origenId, () => []).add(l);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Revisa antes de enviar', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.tinta)),
        const SizedBox(height: 4),
        Text(
          grupos.length > 1
              ? 'Se generarán ${grupos.length} traslados independientes hacia ${e.destinoNombre}.'
              : 'Se enviará a Dirección para autorizar y facturar hacia ${e.destinoNombre}.',
          style: TextStyle(fontSize: 13, color: pal.gris),
        ),
        const SizedBox(height: 12),
        for (final entry in grupos.entries)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(14), border: Border.all(color: pal.borde)),
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: pal.claro(const Color(0xFFECFEFF)),
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(13)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text('${entry.value.first.origenNombre} → ${e.destinoNombre}',
                            style: TextStyle(fontWeight: FontWeight.w800, color: pal.oscuro(cianTraslado))),
                      ),
                      Text(
                        '\$ ${entry.value.fold<double>(0, (s, x) => s + x.subtotal).toStringAsFixed(2)}',
                        style: TextStyle(fontWeight: FontWeight.w800, color: pal.oscuro(cianTraslado), fontFeatures: _tabular),
                      ),
                    ],
                  ),
                ),
                for (final l in entry.value)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    child: Row(
                      children: [
                        FotoProducto(l.imagen, lado: 38, nombre: l.producto),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(l.producto, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, color: pal.tinta)),
                              Text('${l.cantidad} ${l.unidadSalida} → ${l.entraDestino} ${l.unidadEntrada}',
                                  style: TextStyle(fontSize: 12, color: pal.gris)),
                            ],
                          ),
                        ),
                        Text('\$ ${l.subtotal.toStringAsFixed(2)}',
                            style: TextStyle(fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: _tabular)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        TextField(
          controller: notasCtrl,
          maxLines: 3,
          onChanged: (v) => e.notas = v,
          decoration: InputDecoration(
            labelText: 'Observaciones (opcional)',
            hintText: 'Ej. Urgente para reposición…',
            filled: true,
            fillColor: pal.tarjeta,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
      ],
    );
  }
}

class _VistaExito extends StatelessWidget {
  const _VistaExito({required this.enviada, required this.alVolver});
  final Map<String, dynamic> enviada;
  final VoidCallback alVolver;

  @override
  Widget build(BuildContext context) {
    final folios = [for (final x in (enviada['folios'] is List ? enviada['folios'] as List : const [])) aTexto(x)];
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 68,
              height: 68,
              decoration: const BoxDecoration(color: Color(0xFFDCFCE7), shape: BoxShape.circle),
              child: const Icon(Icons.check_rounded, size: 38, color: Color(0xFF15803D)),
            ),
            const SizedBox(height: 14),
            Text('¡Solicitud enviada!', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: pal.tinta)),
            const SizedBox(height: 6),
            Text(aTexto(enviada['msg']), textAlign: TextAlign.center, style: TextStyle(color: pal.gris, height: 1.4)),
            if (folios.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [for (final f in folios) Pastilla(f, fondo: const Color(0xFFECFEFF), letra: cianTraslado, grande: true)],
              ),
            ],
            const SizedBox(height: 22),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: cianTraslado, minimumSize: const Size(220, 48)),
              onPressed: alVolver,
              child: const Text('Volver al chat', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      ),
    );
  }
}
