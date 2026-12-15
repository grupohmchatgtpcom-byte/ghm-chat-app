import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../api/api.dart';
import '../estado/app_estado.dart';
import '../estado/solicitud_ajuste_estado.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/ficha_comun.dart';
import '../ui/foto_producto.dart';
import '../ui/zona_fotos.dart';

const _azulAjuste = Color(0xFF2563EB);

Color _colorAccion(String acc) => switch (acc) {
      'sacar_sistema' => const Color(0xFFDC2626),
      'agregar_sistema' => const Color(0xFF15803D),
      'restar' => const Color(0xFFD97706),
      'sumar' => const Color(0xFF0284C7),
      _ => const Color(0xFF334155),
    };

String _etiquetaAccionCorta(String acc) => switch (acc) {
      'sacar_sistema' => 'Sacar de sistema',
      'agregar_sistema' => 'Añadir a sistema',
      'restar' => 'Restar → otra sede',
      'sumar' => 'Sumar ← otra sede',
      _ => acc,
    };

Future<String?> abrirSolicitudAjuste(BuildContext context, {required Api api}) {
  final app = context.read<AppEstado?>();
  return Navigator.of(context).push<String>(MaterialPageRoute<String>(
    builder: (_) => SolicitudAjustePantalla(
      estado: SolicitudAjusteEstado(api, local: app?.local, miId: app?.arranque?.usuarioId ?? 0),
    ),
  ));
}

class SolicitudAjustePantalla extends StatefulWidget {
  const SolicitudAjustePantalla({super.key, required this.estado});

  final SolicitudAjusteEstado estado;

  @override
  State<SolicitudAjustePantalla> createState() => _SolicitudAjustePantallaState();
}

class _SolicitudAjustePantallaState extends State<SolicitudAjustePantalla> {
  late final SolicitudAjusteEstado _e = widget.estado;
  final _motivoCtrl = TextEditingController();
  final _obsCtrl = TextEditingController();
  final _buscarCtrl = TextEditingController();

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
    _motivoCtrl.dispose();
    _obsCtrl.dispose();
    _buscarCtrl.dispose();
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
          content: const Text('Tienes una solicitud de ajuste sin enviar. ¿Quieres retomarla?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Empezar nueva')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: _azulAjuste),
              onPressed: () => Navigator.pop(d, true),
              child: const Text('Retomar'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      if (seguir == true) {
        _e.restaurar(b);
        _motivoCtrl.text = _e.motivo;
        _obsCtrl.text = _e.observacion;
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
        backgroundColor: mal ? const Color(0xFF991B1B) : null,
      ));
  }

  Future<void> _siguiente() async {
    FocusScope.of(context).unfocus();
    if (_e.paso == 3) {
      final res = await _e.enviar();
      if (!mounted) return;
      if (res.error != null) {
        HapticFeedback.mediumImpact();
        _aviso(res.error!, mal: true);
        return;
      }
      HapticFeedback.lightImpact();
      Navigator.of(context).pop(res.msg ?? '🔧 Solicitud de ajuste enviada');
      return;
    }
    final err = _e.siguiente();
    if (err != null) {
      HapticFeedback.mediumImpact();
      _aviso(err, mal: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _e.paso == 1,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _e.paso > 1) _e.atras();
      },
      child: Scaffold(
        backgroundColor: pal.fondo,
        appBar: AppBar(
          backgroundColor: pal.tarjeta,
          foregroundColor: pal.tinta,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            onPressed: () {
              if (_e.paso > 1) {
                _e.atras();
              } else {
                Navigator.of(context).pop();
              }
            },
          ),
          title: const Text('🔧 Solicitud de ajuste', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(44),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              child: Row(
                children: [
                  for (var i = 0; i < pasosSolicitudAjuste.length; i++) ...[
                    if (i > 0) const SizedBox(width: 6),
                    Expanded(
                      child: InkWell(
                        onTap: (i + 1) < _e.paso ? () => _e.irAPaso(i + 1) : null,
                        borderRadius: BorderRadius.circular(6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              height: 4,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(2),
                                color: (i + 1) == _e.paso
                                    ? _azulAjuste
                                    : ((i + 1) < _e.paso ? const Color(0xFF93C5FD) : pal.borde),
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              '${i + 1}. ${pasosSolicitudAjuste[i]}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: (i + 1) == _e.paso ? FontWeight.w800 : FontWeight.w600,
                                color: (i + 1) == _e.paso ? pal.tinta : pal.gris,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        body: _e.cargando
            ? const Center(child: CircularProgressIndicator())
            : (_e.errorCarga != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_e.errorCarga!, textAlign: TextAlign.center, style: TextStyle(color: pal.tinta, fontSize: 14.5)),
                          const SizedBox(height: 12),
                          FilledButton(onPressed: _e.abrir, child: const Text('Reintentar')),
                        ],
                      ),
                    ),
                  )
                : switch (_e.paso) {
                    1 => _paso1(),
                    2 => _paso2(),
                    _ => _paso3(),
                  }),
        bottomNavigationBar: _e.cargando || _e.errorCarga != null ? null : _barraInferior(),
      ),
    );
  }

  Widget _barraInferior() {
    final resumen = switch (_e.paso) {
      1 => _e.ubicacionesSeleccionadas.isNotEmpty ? _e.ubicacionesSeleccionadas.map(_e.nombreUbicacion).join(', ') : 'Elige ubicación y motivo',
      2 => _e.lineas.isEmpty ? 'Agrega productos' : '${_e.lineas.length} producto${_e.lineas.length == 1 ? '' : 's'}',
      _ => '${_e.lineas.length} producto${_e.lineas.length == 1 ? '' : 's'} · ${_e.resumenUbicaciones()}',
    };
    final etiquetaBtn = switch (_e.paso) {
      1 => 'Siguiente',
      2 => 'Revisar',
      _ => _e.enviando ? 'Enviando...' : 'Enviar solicitud',
    };

    return SafeArea(
      top: false,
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
                  Text('Paso ${_e.paso} de 3', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.gris)),
                  Text(resumen, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.tinta)),
                ],
              ),
            ),
            const SizedBox(width: 12),
            FilledButton(
              key: const ValueKey('btn_ajuste_siguiente'),
              onPressed: _e.enviando ? null : _siguiente,
              style: FilledButton.styleFrom(
                backgroundColor: _e.paso == 3 ? const Color(0xFF15803D) : _azulAjuste,
                minimumSize: const Size(140, 48),
              ),
              child: Text(etiquetaBtn, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _bloque({required String titulo, String? subtitulo, required Widget child}) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(14), border: Border.all(color: pal.borde)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(titulo, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.tinta)),
            if (subtitulo != null) ...[
              const SizedBox(height: 2),
              Text(subtitulo, style: TextStyle(fontSize: 12, color: pal.gris)),
            ],
            const SizedBox(height: 10),
            child,
          ],
        ),
      );

  Widget _paso1() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        _bloque(
          titulo: 'Ubicación(es) principal(es)',
          subtitulo: 'Elige una o varias sedes donde se aplicarán los ajustes.',
          child: _e.ubicaciones.isEmpty
              ? Text('No tienes ubicaciones activas asignadas.', style: TextStyle(color: pal.gris))
              : Column(
                  children: [
                    for (final u in _e.ubicaciones) ...[
                      _opcionRadio(
                        key: ValueKey('aj_loc_${aInt(u['id'])}'),
                        seleccionada: _e.ubicacionesSeleccionadas.contains(aInt(u['id'])),
                        multiple: _e.ubicaciones.length > 1,
                        titulo: aTexto(u['nombre']),
                        ayuda: aBool(u['cuenta_por_empaque']) ? 'Cuenta por bultos / empaque' : '',
                        alTocar: () => _e.alternarUbicacion(aInt(u['id'])),
                      ),
                      const SizedBox(height: 6),
                    ],
                  ],
                ),
        ),
        if (_e.conteosHabilitados && _e.ubicacionesSeleccionadas.length == 1 && _e.locationId > 0)
          _bloque(
            titulo: 'Conteo aplicado de referencia (opcional)',
            subtitulo: 'Solo lectura: sirve para corregir diferencias sin modificar el conteo original.',
            child: _e.cargandoConteos
                ? const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: LinearProgressIndicator())
                : DropdownButtonFormField<int>(
                    key: ValueKey('aj_conteo_${_e.locationId}_${_e.inventoryCountId}'),
                    initialValue: _e.conteos.any((c) => aInt(c['id']) == _e.inventoryCountId) ? _e.inventoryCountId : 0,
                    isExpanded: true,
                    decoration: InputDecoration(
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(11)),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    ),
                    items: [
                      const DropdownMenuItem<int>(value: 0, child: Text('Sin vincular a un conteo')),
                      for (final c in _e.conteos)
                        DropdownMenuItem<int>(
                          value: aInt(c['id']),
                          child: Text(aTexto(c['label']), overflow: TextOverflow.ellipsis),
                        ),
                    ],
                    onChanged: (v) => _e.elegirConteo(v ?? 0),
                  ),
          ),
        _bloque(
          titulo: 'Motivo del ajuste',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final m in _e.motivos) ...[
                _opcionRadio(
                  seleccionada: _e.motivo.trim() == aTexto(m['texto']),
                  titulo: aTexto(m['texto']),
                  ayuda: aTexto(m['ayuda']),
                  alTocar: () {
                    final t = aTexto(m['texto']);
                    _motivoCtrl.text = t;
                    _e.cambiarMotivo(t);
                  },
                ),
                const SizedBox(height: 6),
              ],
              const SizedBox(height: 4),
              TextField(
                key: const ValueKey('aj_inp_motivo'),
                controller: _motivoCtrl,
                maxLength: 255,
                onChanged: _e.cambiarMotivo,
                decoration: InputDecoration(
                  hintText: 'O escribe un motivo específico...',
                  counterText: '',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(11)),
                ),
              ),
            ],
          ),
        ),
        _bloque(
          titulo: 'Observación (opcional)',
          child: TextField(
            controller: _obsCtrl,
            maxLines: 3,
            maxLength: 2000,
            onChanged: _e.cambiarObservacion,
            decoration: InputDecoration(
              hintText: 'Detalles adicionales para Dirección u Operaciones...',
              counterText: '',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(11)),
            ),
          ),
        ),
      ],
    );
  }

  Widget _opcionRadio({Key? key, required bool seleccionada, bool multiple = false, required String titulo, String ayuda = '', required VoidCallback alTocar}) {
    return InkWell(
      key: key,
      onTap: alTocar,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: seleccionada ? pal.claro(const Color(0xFFEFF6FF)) : pal.superficie,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: seleccionada ? _azulAjuste : pal.borde, width: seleccionada ? 1.5 : 1),
        ),
        child: Row(
          children: [
            Icon(
              multiple
                  ? (seleccionada ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded)
                  : (seleccionada ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded),
              size: 20,
              color: seleccionada ? _azulAjuste : pal.gris,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(titulo, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta)),
                  if (ayuda.isNotEmpty) Text(ayuda, style: TextStyle(fontSize: 12, color: pal.gris)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _paso2() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        _bloque(
          titulo: 'Buscar productos · ${_e.nombreUbicacion(_e.locationId)}',
          subtitulo: _e.inventoryCountId > 0 ? 'Referencia: Conteo #${_e.inventoryCountId}' : 'Busca por nombre o SKU para añadirlos.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_e.ubicacionesParaPaso2.length > 1) ...[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final sid in _e.ubicacionesParaPaso2)
                      ChoiceChip(
                        key: ValueKey('aj_activa_$sid'),
                        selected: _e.locationId == sid,
                        selectedColor: _azulAjuste,
                        label: Text(
                          _e.nombreUbicacion(sid),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: _e.locationId == sid ? Colors.white : pal.tinta,
                          ),
                        ),
                        onSelected: (_) {
                          _buscarCtrl.clear();
                          _e.activarUbicacion(sid);
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 8),
              ],
              TextField(
                key: const ValueKey('aj_inp_buscar'),
                controller: _buscarCtrl,
                onChanged: _e.buscarProductos,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _buscarCtrl.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () {
                            _buscarCtrl.clear();
                            _e.limpiarResultados();
                          },
                        )
                      : null,
                  hintText: 'Nombre o SKU del producto...',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(11)),
                ),
              ),
              if (_e.inventoryCountId > 0) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    ActionChip(
                      avatar: const Icon(Icons.difference_outlined, size: 16),
                      label: const Text('Cargar diferencias del conteo'),
                      onPressed: _e.cargandoItemsConteo
                          ? null
                          : () async {
                              final err = await _e.cargarItemsConteo(soloDiferencias: true);
                              if (err != null) _aviso(err, mal: true);
                            },
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.inventory_2_outlined, size: 16),
                      label: const Text('Cargar todos del conteo'),
                      onPressed: _e.cargandoItemsConteo
                          ? null
                          : () async {
                              final err = await _e.cargarItemsConteo(soloDiferencias: false);
                              if (err != null) _aviso(err, mal: true);
                            },
                    ),
                  ],
                ),
              ],
              if (_e.buscando || _e.cargandoItemsConteo)
                const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator()),
              if (_e.resultados.isNotEmpty) ...[
                const SizedBox(height: 8),
                for (final p in _e.resultados)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Material(
                      color: pal.superficie,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11), side: BorderSide(color: pal.borde)),
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        key: ValueKey('aj_res_${aInt(p['variation_id'])}'),
                        dense: true,
                        leading: FotoProducto(aTexto(p['foto']), lado: 40, nombre: aTexto(p['nombre'])),
                        title: Text(aTexto(p['nombre']), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.tinta)),
                        subtitle: Text(
                          '${aTexto(p['sku']).isNotEmpty ? 'SKU: ${aTexto(p['sku'])} · ' : ''}Stock: ${aTexto(p['stock_texto'])}',
                          style: TextStyle(fontSize: 12, color: pal.gris),
                        ),
                        trailing: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(color: pal.claro(const Color(0xFFEFF6FF)), borderRadius: BorderRadius.circular(999)),
                          child: const Text('+ Agregar', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: _azulAjuste)),
                        ),
                        onTap: () {
                          _e.agregarProducto(p);
                          _buscarCtrl.clear();
                          _e.limpiarResultados();
                        },
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
        if (_e.lineas.isEmpty)
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(14), border: Border.all(color: pal.borde)),
            child: Text('Aún no has agregado productos. Usa el buscador de arriba para añadir uno o más.',
                textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: pal.gris)),
          )
        else
          for (var i = 0; i < _e.lineas.length; i++) _tarjetaLinea(i, _e.lineas[i]),
      ],
    );
  }

  Widget _tarjetaLinea(int idx, LineaSolicitudAjuste l) {
    final locA = l.locationId > 0 ? l.locationId : _e.locationId;
    final locANombre = l.locationNombre.isNotEmpty ? l.locationNombre : _e.nombreUbicacion(locA);
    final otras = _e.otrasUbicacionesDe(locA);
    return Container(
      key: ValueKey('aj_linea_${locA}_${l.variationId}'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(14), border: Border.all(color: pal.borde)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FotoProducto(l.foto, lado: 42, nombre: l.nombre),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (locANombre.isNotEmpty) ...[
                      Pastilla('📍 $locANombre', fondo: pal.claro(const Color(0xFFEEF2FF)), letra: const Color(0xFF1E40AF)),
                      const SizedBox(height: 3),
                    ],
                    Text(l.nombre, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
                    Text(
                      '${l.sku.isNotEmpty ? 'SKU: ${l.sku} · ' : ''}Stock: ${l.stockTexto}${l.conteoDiff != null ? ' · Ref. conteo: ${l.conteoDiff! > 0 ? '+' : ''}${l.conteoDiff}' : ''}',
                      style: TextStyle(fontSize: 12, color: pal.gris),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.close_rounded, color: Color(0xFFB91C1C), size: 20),
                onPressed: () => _e.quitarLinea(idx),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final acc in const ['sacar_sistema', 'agregar_sistema', 'restar', 'sumar'])
                ChoiceChip(
                  key: ValueKey('aj_acc_${idx}_$acc'),
                  selected: l.accion == acc,
                  selectedColor: _colorAccion(acc),
                  label: Text(
                    _etiquetaAccionCorta(acc),
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: l.accion == acc ? Colors.white : pal.tinta,
                    ),
                  ),
                  onSelected: (_) => _e.cambiarAccion(idx, acc),
                ),
            ],
          ),
          if (l.requiereDestino) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: pal.claro(const Color(0xFFFFFBEB)),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: pal.claro(const Color(0xFFFDE68A))),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    l.accion == 'restar' ? 'Enviar stock hacia (Sede B):' : 'Traer stock desde (Sede B):',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFF92400E))),
                  ),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<int>(
                    key: ValueKey('aj_dest_${idx}_${l.ubicacionDestinoId}'),
                    initialValue: otras.any((o) => aInt(o['id']) == l.ubicacionDestinoId) ? l.ubicacionDestinoId : 0,
                    isExpanded: true,
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: pal.tarjeta,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(9)),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    ),
                    items: [
                      const DropdownMenuItem<int>(value: 0, child: Text('Selecciona la otra sede...')),
                      for (final o in otras)
                        DropdownMenuItem<int>(value: aInt(o['id']), child: Text(aTexto(o['nombre']), overflow: TextOverflow.ellipsis)),
                    ],
                    onChanged: (v) => _e.cambiarDestino(idx, v ?? 0),
                  ),
                  if (l.stockDestinoTexto.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Stock en ${_e.nombreUbicacion(l.ubicacionDestinoId)}: ${l.stockDestinoTexto}',
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.oscuro(const Color(0xFF92400E))),
                    ),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Container(
                decoration: BoxDecoration(border: Border.all(color: pal.borde), borderRadius: BorderRadius.circular(10)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.remove_rounded),
                      onPressed: () => _e.cambiarCantidad(idx, l.cantidad > 1 ? l.cantidad - 1 : 1),
                    ),
                    SizedBox(
                      width: 62,
                      child: TextFormField(
                        key: ValueKey('aj_cant_${idx}_${l.cantidad}'),
                        initialValue: l.cantidad == l.cantidad.roundToDouble() ? '${l.cantidad.toInt()}' : '${l.cantidad}',
                        textAlign: TextAlign.center,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(border: InputBorder.none, isDense: true),
                        style: TextStyle(fontWeight: FontWeight.w800, color: pal.tinta),
                        onChanged: (v) {
                          final n = double.tryParse(v.replaceAll(',', '.'));
                          if (n != null) _e.cambiarCantidad(idx, n);
                        },
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.add_rounded),
                      onPressed: () => _e.cambiarCantidad(idx, l.cantidad + 1),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(l.unidad, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.gris)),
              const Spacer(),
              if (!l.requiereDestino)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Checkbox(
                      value: l.afectaDiferencial,
                      visualDensity: VisualDensity.compact,
                      onChanged: (v) => _e.cambiarAfectaDiferencial(idx, v ?? false),
                    ),
                    Text('Diferencial', style: TextStyle(fontSize: 12, color: pal.gris)),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 6),
          TextFormField(
            initialValue: l.observacion,
            maxLength: 255,
            onChanged: (v) => _e.cambiarNota(idx, v),
            decoration: InputDecoration(
              isDense: true,
              counterText: '',
              hintText: 'Nota de línea (opcional)',
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(9)),
              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            ),
          ),
          const SizedBox(height: 8),
          Text('Fotos soporte (opcional, hasta ${_e.maxFotosPorItem})', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.gris)),
          const SizedBox(height: 2),
          Builder(
            builder: (context) {
              final fotosSoporte = <File>[
                for (final p in l.fotosSoportePaths)
                  if (p.isNotEmpty) File(p),
              ];
              return ZonaFotos(
                clave: 'aj_soporte_$idx',
                titulo: 'Soporte · ${l.nombre}',
                lista: fotosSoporte,
                max: _e.maxFotosPorItem,
                ocupado: _e.enviando,
                alCambiar: () => _e.ponerFotosSoporte(idx, [for (final f in fotosSoporte) f.path]),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _paso3() {
    Widget filaRes(String k, String v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text(k, style: TextStyle(fontSize: 13, color: pal.gris))),
              const SizedBox(width: 10),
              Expanded(child: Text(v, textAlign: TextAlign.right, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.tinta))),
            ],
          ),
        );

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        _bloque(
          titulo: 'Resumen de la solicitud',
          subtitulo: 'Al enviar quedará en estado Solicitada y llegará la ficha al grupo Solicitudes de ajuste.',
          child: Column(
            children: [
              filaRes('Ubicación(es) principal(es)', _e.resumenUbicaciones()),
              filaRes('Conteo de referencia', _e.inventoryCountId > 0 ? 'Conteo #${_e.inventoryCountId}' : 'Sin conteo vinculado'),
              filaRes('Motivo', _e.motivo.trim()),
              if (_e.observacion.trim().isNotEmpty) filaRes('Observación', _e.observacion.trim()),
            ],
          ),
        ),
        _bloque(
          titulo: 'Productos (${_e.lineas.length})',
          child: Column(
            children: [
              for (final l in _e.lineas)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  decoration: BoxDecoration(border: Border(top: BorderSide(color: pal.rayaSuave))),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(child: Text(l.nombre, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.tinta))),
                          const SizedBox(width: 8),
                          Text(
                            '${l.cantidad == l.cantidad.roundToDouble() ? l.cantidad.toInt() : l.cantidad} ${l.unidad}',
                            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.tinta),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Pastilla(
                            '📍 ${l.locationNombre.isNotEmpty ? l.locationNombre : _e.nombreUbicacion(l.locationId)}',
                            fondo: pal.claro(const Color(0xFFEEF2FF)),
                            letra: const Color(0xFF1E40AF),
                          ),
                          Pastilla(
                            '${_etiquetaAccionCorta(l.accion)}${l.requiereDestino ? ' · ${_e.nombreUbicacion(l.ubicacionDestinoId)}' : ''}',
                            fondo: _colorAccion(l.accion),
                            letra: Colors.white,
                          ),
                          if (l.fotosSoportePaths.isNotEmpty)
                            Pastilla(
                              l.fotosSoportePaths.length == 1
                                  ? '📷 1 foto soporte'
                                  : '📷 ${l.fotosSoportePaths.length} fotos soporte',
                              fondo: pal.claro(const Color(0xFFDCFCE7)),
                              letra: const Color(0xFF166534),
                            ),
                          if (l.observacion.trim().isNotEmpty)
                            Text(l.observacion.trim(), style: TextStyle(fontSize: 12, color: pal.gris)),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
