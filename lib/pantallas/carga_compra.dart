import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../api/api.dart';
import '../api/borradores.dart';
import '../estado/app_estado.dart';
import '../estado/carga_compra_estado.dart';
import '../estado/compra_telefono_estado.dart' show cantCompra, empaquesAOfrecer, enCaja, numCompra;
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/camara.dart';
import '../ui/ficha_comun.dart';
import '../ui/foto_producto.dart';
import 'visor_imagenes.dart';

// «Solicitud de carga de compra» del ⊞ (app 0.9.12, 30 oct 2026). Marcos (para la web): «una herramienta nueva de
// solicitud de carga de compra, en el grupo de carga de compra», «que tenga un flujo estilo app, intuitivo, fácil». Es
// la pantalla del chat web (`chat/carga_compra.blade.php`) en nativo, con sus cuatro pasos —proveedor, productos,
// fotos y revisar—, lo que se lleva a la vista abajo todo el tiempo y el «atrás» que retrocede un paso. Las fotos, con
// la cámara DENTRO de la app (`pedirFoto`): con la del teléfono, Android puede cerrar la app y la foto se pierde. Lo
// escrito y los archivos se guardan en el teléfono ([Borrador]) hasta enviarla.

Color get _suelo => pal.pantalla(pal.superficie);
Color get _papel => pal.tarjeta;
Color get _hueco => pal.claro(const Color(0xFFF8FAFC));
Color get _tinta => pal.tinta;
Color get _tinta2 => pal.oscuro(const Color(0xFF334155));
Color get _gris => pal.oscuro(const Color(0xFF475569));
Color get _linea => pal.claro(const Color(0xFFE2E8F0));
Color get _acento => pal.oscuro(const Color(0xFF0F766E));
Color get _acentoVelo => pal.claro(const Color(0xFFCCFBF1));
Color get _rojo => pal.oscuro(const Color(0xFFB91C1C));
Color get _rojoVelo => pal.claro(const Color(0xFFFEE2E2));

const _tabular = [FontFeature.tabularFigures()];

/// Abre la herramienta. Devuelve el aviso para el chat («SC-… enviada.»), o null si se cerró sin enviar.
Future<String?> abrirCargaCompra(BuildContext context, {required Api api}) {
  final app = context.read<AppEstado?>();
  return Navigator.of(context).push<String>(MaterialPageRoute<String>(
    builder: (_) => CargaCompraPantalla(estado: CargaCompraEstado(api, local: app?.local, miId: app?.arranque?.usuarioId ?? 0)),
  ));
}

class CargaCompraPantalla extends StatefulWidget {
  const CargaCompraPantalla({super.key, required this.estado});

  final CargaCompraEstado estado;

  @override
  State<CargaCompraPantalla> createState() => _CargaCompraPantallaState();
}

class _CargaCompraPantallaState extends State<CargaCompraPantalla> {
  // El estado se guarda UNA vez: el `builder` de la ruta vuelve a correr cuando se reconstruye el Navigator (al
  // cambiar la apariencia, p. ej. el modo noche automático) y trae un estado nuevo, sin abrir (18 nov 2026).
  late final CargaCompraEstado _e = widget.estado;
  final _correlativo = TextEditingController();
  final _notas = TextEditingController();
  final _scroll = ScrollController();
  bool _abriendo = true;
  double _progreso = 0;

  @override
  void initState() {
    super.initState();
    _e.addListener(_alCambiar);
    _abrir();
  }

  @override
  void dispose() {
    _e.removeListener(_alCambiar);
    _e.cerrar();
    _correlativo.dispose();
    _notas.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  /// Con una a medias, primero la pregunta de siempre; luego se carga lo del servidor.
  Future<void> _abrir() async {
    final b = await _e.leerBorrador();
    if (!mounted) return;
    if (b != null) {
      final seguir = await preguntarSiSeguirBorrador(context, titulo: 'una solicitud de carga');
      if (!mounted) return;
      if (seguir) {
        _e.restaurar(b);
        _correlativo.text = _e.correlativo;
        _notas.text = _e.notas;
      } else {
        await _e.descartarBorrador();
      }
    }
    await _e.abrir();
    if (mounted) setState(() => _abriendo = false);
  }

  void _aviso(String t, {bool mal = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(t),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 84),
        backgroundColor: mal ? const Color(0xFF991B1B) : null,
      ));
  }

  void _siguiente() {
    FocusScope.of(context).unfocus();
    if (_e.paso == pasosCarga.length) {
      _enviar();
      return;
    }
    final error = _e.siguiente();
    if (error != null) {
      HapticFeedback.mediumImpact();
      _aviso(error, mal: true);
    } else if (_scroll.hasClients) {
      _scroll.jumpTo(0);
    }
  }

  Future<void> _enviar() async {
    setState(() => _progreso = 0);
    final error = await _e.enviar(alProgreso: (p) {
      if (mounted) setState(() => _progreso = p);
    });
    if (!mounted) return;
    if (error != null) {
      HapticFeedback.mediumImpact();
      _aviso(error, mal: true);
    } else {
      HapticFeedback.lightImpact();
    }
  }

  // ── Pintar ─────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final enviada = _e.enviada;
    return PopScope(
      canPop: enviada != null || _e.paso <= 1 || _e.inicio == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_e.enviando) _e.atras();
      },
      child: Scaffold(
        backgroundColor: _suelo,
        body: SafeArea(
          child: _abriendo || (_e.cargando && _e.inicio == null)
              ? const CargandoFicha()
              : _e.inicio == null
                  ? Column(
                      children: [
                        Align(alignment: Alignment.centerLeft, child: IconButton(onPressed: () => Navigator.of(context).maybePop(), icon: const Icon(Icons.close_rounded))),
                        Expanded(child: CargandoFicha(error: _e.error, alReintentar: _e.abrir)),
                      ],
                    )
                  : enviada != null
                      ? _Enviada(e: _e, alListo: () => Navigator.of(context).pop(_e.mensajeEnviada), alOtra: _otra)
                      : Column(
                          children: [
                            _cabecera(),
                            Expanded(
                              child: ListView(
                                controller: _scroll,
                                padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
                                children: switch (_e.paso) {
                                  1 => _paso1(),
                                  2 => _paso2(),
                                  3 => _paso3(),
                                  _ => _paso4(),
                                },
                              ),
                            ),
                            _pie(),
                          ],
                        ),
        ),
      ),
    );
  }

  void _otra() {
    _correlativo.clear();
    _notas.clear();
    _e.otra();
  }

  Widget _cabecera() {
    final p = _e.paso;
    return Container(
      color: _papel,
      padding: const EdgeInsets.fromLTRB(4, 4, 14, 12),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                tooltip: p <= 1 ? 'Cerrar' : 'Atrás',
                onPressed: () {
                  if (!_e.atras()) Navigator.of(context).maybePop();
                },
                icon: Icon(p <= 1 ? Icons.close_rounded : Icons.arrow_back_rounded, color: _tinta),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(const ['¿De quién y a dónde?', '¿Qué llegó?', 'La factura y las fotos', 'Revisa y envía'][p - 1],
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _tinta)),
                    Text('Paso $p de ${pasosCarga.length}${_e.numero.isEmpty ? '' : ' · ${_e.numero}'}',
                        style: TextStyle(fontSize: 13, color: _gris, fontFeatures: _tabular)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          // Los cuatro pasos: los ya hechos se tocan para volver.
          Row(
            children: [
              for (var n = 1; n <= pasosCarga.length; n++) ...[
                if (n > 1) const SizedBox(width: 6),
                Expanded(
                  child: InkWell(
                    key: ValueKey('paso_$n'),
                    onTap: n < p ? () => _e.irA(n) : null,
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOut,
                            height: 4,
                            decoration: BoxDecoration(color: n <= p ? _acento : _linea, borderRadius: BorderRadius.circular(4)),
                          ),
                          const SizedBox(height: 4),
                          Text(pasosCarga[n - 1],
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, fontWeight: n == p ? FontWeight.w800 : FontWeight.w600, color: n <= p ? _tinta2 : _gris)),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _pie() {
    final ultimo = _e.paso == pasosCarga.length;
    final n = _e.lineas.length;
    final resumen = n == 0
        ? 'Sin productos todavía'
        : '$n producto${n == 1 ? '' : 's'} · ${cantCompra(_e.totalUnidades)} unidad${_e.totalUnidades == 1 ? '' : 'es'}';
    return Material(
      color: _papel,
      elevation: 8,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: Row(
          children: [
            Expanded(
              child: Text(resumen, maxLines: 2, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _tinta2, fontFeatures: _tabular)),
            ),
            const SizedBox(width: 10),
            SizedBox(
              height: 52,
              child: FilledButton(
                key: const ValueKey('carga_seguir'),
                onPressed: _e.enviando ? null : _siguiente,
                style: FilledButton.styleFrom(
                  backgroundColor: _acento,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
                child: _e.enviando
                    ? Row(mainAxisSize: MainAxisSize.min, children: [
                        SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white, value: _progreso > 0 && _progreso < 1 ? _progreso : null)),
                        const SizedBox(width: 10),
                        Text(_progreso > 0 && _progreso < 1 ? 'Subiendo ${(_progreso * 100).round()} %' : 'Enviando…', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                      ])
                    : Text(ultimo ? 'Enviar la solicitud' : 'Seguir', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Paso 1: la ubicación, el proveedor y la factura ────────

  List<Widget> _paso1() {
    final u = _e.ubicacionElegida;
    final p = _e.proveedor;
    return [
      _Eleccion(
        key: const ValueKey('elegir_ubicacion'),
        icono: Icons.store_mall_directory_outlined,
        etiqueta: '¿Dónde llegó la mercancía?',
        valor: u == null ? null : aTexto(u['nombre']),
        pista: 'Elige la ubicación${_e.ubicaciones.length > 1 ? ' (atiendes ${_e.ubicaciones.length})' : ''}',
        error: _e.errores['ubicacion'],
        alTocar: _e.ubicaciones.length == 1 && u != null ? null : _elegirUbicacion,
      ),
      const SizedBox(height: 10),
      _Eleccion(
        key: const ValueKey('elegir_proveedor'),
        icono: Icons.local_shipping_outlined,
        etiqueta: 'Proveedor',
        valor: p == null ? null : aTexto(p['nombre']),
        detalle: p == null ? null : aTexto(p['detalle']),
        pista: 'Búscalo por nombre o código',
        error: _e.errores['proveedor'],
        alTocar: _elegirProveedor,
      ),
      const SizedBox(height: 14),
      _Campo(
        etiqueta: 'Número de la factura o nota de entrega',
        child: TextField(
          key: const ValueKey('carga_correlativo'),
          controller: _correlativo,
          maxLength: 100,
          textCapitalization: TextCapitalization.characters,
          onChanged: (t) {
            _e.correlativo = t;
            _e.cambio();
          },
          decoration: _decoracion('Opcional · ej. 00012345'),
        ),
      ),
      _Campo(
        etiqueta: 'Notas para compras',
        child: TextField(
          key: const ValueKey('carga_notas'),
          controller: _notas,
          maxLength: 2000,
          minLines: 2,
          maxLines: 5,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (t) {
            _e.notas = t;
            _e.cambio();
          },
          decoration: _decoracion('Opcional · algo que deban saber'),
        ),
      ),
    ];
  }

  InputDecoration _decoracion(String pista) => InputDecoration(
        hintText: pista,
        counterText: '',
        filled: true,
        fillColor: _papel,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: _linea)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: _linea)),
      );

  Future<void> _elegirUbicacion() async {
    final r = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: _papel,
      builder: (_) => _HojaUbicaciones(ubicaciones: _e.ubicaciones, actual: _e.ubicacion),
    );
    if (r == null) return;
    _e.ubicacion = r;
    _e.errores = Map.of(_e.errores)..remove('ubicacion');
    _e.cambio();
  }

  Future<void> _elegirProveedor() async {
    final r = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: _papel,
      builder: (_) => _HojaBuscar(
        titulo: 'Elige el proveedor',
        pista: 'Por nombre, empresa o código',
        buscar: _e.buscarProveedores,
        fila: (x, _) => ListTile(
          title: Text(aTexto(x['nombre']), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: _tinta)),
          subtitle: aTexto(x['detalle']).isEmpty ? null : Text(aTexto(x['detalle']), style: TextStyle(fontSize: 13, color: _gris)),
        ),
      ),
    );
    if (r == null) return;
    _e.proveedor = {'id': aInt(r['id']), 'nombre': aTexto(r['nombre']), 'detalle': aTexto(r['detalle'])};
    _e.errores = Map.of(_e.errores)..remove('proveedor');
    _e.cambio();
  }

  // ── Paso 2: los productos ──────────────────────────────────

  List<Widget> _paso2() {
    final lineas = _e.lineas;
    return [
      if (_e.errores['lineas'] != null) _Error(_e.errores['lineas']!),
      if (lineas.isEmpty)
        Container(
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(color: _papel, borderRadius: BorderRadius.circular(22), border: Border.all(color: _linea)),
          child: Column(
            children: [
              Icon(Icons.inventory_2_outlined, size: 44, color: _acento),
              const SizedBox(height: 10),
              Text('Agrega lo que llegó', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _tinta)),
              const SizedBox(height: 4),
              Text('Por bulto o unidad: la cuenta de unidades la ves en cada uno.', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: _gris)),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton.icon(
                  key: const ValueKey('agregar_primero'),
                  onPressed: _agregarProducto,
                  style: FilledButton.styleFrom(backgroundColor: _acento, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                  icon: const Icon(Icons.add),
                  label: const Text('Agregar el primer producto', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ),
        )
      else ...[
        for (var i = 0; i < lineas.length; i++) _TarjetaLinea(e: _e, i: i, error: _e.errores['linea_$i'], alTocar: () => _editar(i)),
        const SizedBox(height: 4),
        OutlinedButton.icon(
          key: const ValueKey('agregar_otro'),
          onPressed: _agregarProducto,
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 52),
            foregroundColor: _acento,
            side: BorderSide(color: _acento.withValues(alpha: 0.5), width: 1.5),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          ),
          icon: const Icon(Icons.add),
          label: const Text('Agregar otro producto', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        ),
      ],
    ];
  }

  Future<void> _agregarProducto() async {
    final r = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: _papel,
      builder: (_) => _HojaBuscar(
        titulo: 'Agregar un producto',
        pista: 'Por nombre o código del producto',
        buscar: _e.buscarProductos,
        fila: (x, _) {
          final ya = _e.lineas.any((l) => aInt(l['variation_id']) == aInt(x['variation_id']));
          return ListTile(
            leading: FotoProducto(aTexto(x['foto']), lado: 44, nombre: aTexto(x['nombre'])),
            title: Text(aTexto(x['nombre']), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _tinta)),
            subtitle: Text(aTexto(x['sku']), style: TextStyle(fontSize: 13, color: _gris)),
            trailing: ya ? Text('Ya está', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _acento)) : null,
          );
        },
      ),
    );
    if (r == null || !mounted) return;
    try {
      final i = await _e.agregar(aInt(r['variation_id']));
      if (mounted) await _editar(i, nueva: true);
    } on ApiError catch (x) {
      _aviso(x.sinRed ? '${x.avisoCorto}: no se pudo agregar.' : x.mensaje, mal: true);
    }
  }

  Future<void> _editar(int i, {bool nueva = false}) async {
    if (i < 0 || i >= _e.lineas.length) return;
    final quitar = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: _papel,
      builder: (_) => _EditorLinea(e: _e, l: _e.lineas[i], nueva: nueva),
    );
    if (quitar == true) {
      _e.quitarLinea(i);
    } else {
      _e.errores = Map.of(_e.errores)
        ..remove('linea_$i')
        ..remove('lineas');
      _e.cambio();
    }
  }

  // ── Paso 3: la factura y las fotos ─────────────────────────

  List<Widget> _paso3() {
    return [
      _Archivos(
        titulo: 'La factura o nota de entrega',
        ayuda: 'Una foto clara o el PDF. De ${_e.minDocs} a ${_e.maxDocs}.',
        archivos: _e.documentos,
        maximo: _e.maxDocs,
        error: _e.errores['docs'],
        acciones: [
          ('doc_camara', Icons.photo_camera_outlined, 'Tomar foto', () => _tomar(documento: true)),
          ('doc_archivo', Icons.attach_file, 'Elegir archivo', _elegirDocumento),
        ],
        alQuitar: (a) {
          _e.documentos.remove(a);
          _e.cambio();
        },
        alVer: (a) => _ver(_e.documentos, a),
      ),
      const SizedBox(height: 12),
      _Archivos(
        titulo: 'Fotos de la mercancía',
        ayuda: 'Los bultos, la tarima o lo que llegó. De ${_e.minFotos} a ${_e.maxFotos}.',
        archivos: _e.fotos,
        maximo: _e.maxFotos,
        error: _e.errores['fotos'],
        acciones: [
          ('foto_camara', Icons.photo_camera_outlined, 'Tomar fotos', () => _tomar(documento: false)),
          ('foto_galeria', Icons.photo_library_outlined, 'Galería', _galeria),
        ],
        alQuitar: (a) {
          _e.fotos.remove(a);
          _e.cambio();
        },
        alVer: (a) => _ver(_e.fotos, a),
      ),
    ];
  }

  /// Agrega [nuevos] a [lista] hasta su tope, copiados a la carpeta del borrador; dice lo que no entró.
  Future<void> _agregarArchivos(List<ArchivoCarga> nuevos, {required bool documento}) async {
    final lista = documento ? _e.documentos : _e.fotos;
    final tope = documento ? _e.maxDocs : _e.maxFotos;
    String? problema;
    var fuera = 0;
    for (final a in nuevos) {
      if (lista.length >= tope) {
        fuera++;
        continue;
      }
      final p = _e.problemaDe(a, documento: documento);
      if (p != null) {
        problema ??= p;
        continue;
      }
      lista.add(ArchivoCarga(await _e.copiar(a.archivo), a.nombre));
    }
    _e.errores = Map.of(_e.errores)..remove(documento ? 'docs' : 'fotos');
    _e.cambio();
    if (problema != null) {
      _aviso(problema, mal: true);
    } else if (fuera > 0) {
      _aviso('Caben $tope: ${fuera == 1 ? 'una quedó' : '$fuera quedaron'} fuera.', mal: true);
    }
  }

  Future<void> _tomar({required bool documento}) async {
    final lista = documento ? _e.documentos : _e.fotos;
    if (lista.length >= (documento ? _e.maxDocs : _e.maxFotos)) {
      _aviso('Ya están las ${documento ? _e.maxDocs : _e.maxFotos} que caben.', mal: true);
      return;
    }
    final x = await pedirFoto(context, ImageSource.camera, lado: 1600, calidad: 82);
    if (x == null || !mounted) return;
    await _agregarArchivos([ArchivoCarga(File(x.path), '${documento ? 'factura' : 'mercancia'}_${DateTime.now().millisecondsSinceEpoch}.jpg')], documento: documento);
  }

  Future<void> _galeria() async {
    try {
      final xs = await ImagePicker().pickMultiImage(maxWidth: 1600, maxHeight: 1600, imageQuality: 82);
      if (xs.isEmpty || !mounted) return;
      await _agregarArchivos([for (final x in xs) ArchivoCarga(File(x.path), x.name.isEmpty ? 'foto_${DateTime.now().millisecondsSinceEpoch}.jpg' : x.name)], documento: false);
    } on PlatformException {
      _aviso('No se pudo abrir la galería.', mal: true);
    }
  }

  Future<void> _elegirDocumento() async {
    final ext = {..._e.extDocumento, ..._e.extFoto}.toList();
    try {
      final r = await FilePicker.pickFiles(type: ext.isEmpty ? FileType.any : FileType.custom, allowedExtensions: ext.isEmpty ? null : ext, allowMultiple: true);
      final elegidos = [
        for (final f in r?.files ?? const <PlatformFile>[])
          if (f.path case final p?) ArchivoCarga(File(p), f.name.isEmpty ? p.split('/').last : f.name),
      ];
      if (elegidos.isEmpty || !mounted) return;
      await _agregarArchivos(elegidos, documento: true);
    } on PlatformException {
      _aviso('No se pudo abrir el selector de archivos.', mal: true);
    }
  }

  Future<void> _ver(List<ArchivoCarga> lista, ArchivoCarga a) async {
    if (!a.esImagen) {
      _aviso(a.nombre);
      return;
    }
    final imagenes = lista.where((x) => x.esImagen).toList();
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => VisorImagenes(titulo: a.nombre, inicial: imagenes.indexOf(a).clamp(0, imagenes.length - 1), imagenes: [for (final x in imagenes) FileImage(x.archivo)]),
    ));
  }

  // ── Paso 4: revisar ────────────────────────────────────────

  List<Widget> _paso4() {
    final u = _e.ubicacionElegida;
    final p = _e.proveedor;
    return [
      if (_e.errores['general'] != null) _Error(_e.errores['general']!),
      _Resumen(
        titulo: 'Proveedor',
        alCambiar: () => _e.irA(1),
        filas: [
          ('Llegó a', u == null ? '—' : aTexto(u['nombre'])),
          ('Proveedor', p == null ? '—' : aTexto(p['nombre'])),
          if (_e.correlativo.trim().isNotEmpty) ('Factura', _e.correlativo.trim()),
          if (_e.notas.trim().isNotEmpty) ('Notas', _e.notas.trim()),
        ],
      ),
      _Resumen(
        titulo: 'Productos (${_e.lineas.length})',
        alCambiar: () => _e.irA(2),
        filas: [for (final l in _e.lineas) (aTexto(l['nombre']), _cuanto(l))],
        pie: 'En total, ${cantCompra(_e.totalUnidades)} unidad${_e.totalUnidades == 1 ? '' : 'es'}',
      ),
      _Resumen(
        titulo: 'Archivos',
        alCambiar: () => _e.irA(3),
        filas: [
          ('Factura', '${_e.documentos.length} archivo${_e.documentos.length == 1 ? '' : 's'}'),
          ('Mercancía', '${_e.fotos.length} foto${_e.fotos.length == 1 ? '' : 's'}'),
        ],
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
        child: Text('Al enviarla, compras la verifica y la carga. Su ficha llega al grupo «Cargas de compra».', style: TextStyle(fontSize: 13.5, height: 1.4, color: _gris)),
      ),
    ];
  }
}

/// «3 bultos × 12 = 36 unidades», «5 unidades».
String _cuanto(Map<String, dynamic> l) {
  final emp = aTexto(l['empaque']);
  final e = empaquesCarga[emp] ?? empaquesCarga['unidad']!;
  final cajas = aNum(l['cajas']);
  final total = unidadesDe(l);
  if (emp == 'unidad') return '${cantCompra(total)} ${total == 1 ? 'unidad' : 'unidades'}';
  if (!(aNum(l['uds']) > 1)) return '${cantCompra(cajas)} ${cajas == 1 ? e.$1 : e.$2} · falta cuántas trae';
  return '${cantCompra(cajas)} ${cajas == 1 ? e.$1 : e.$2} × ${cantCompra(aNum(l['uds']))} = ${cantCompra(total)} ${total == 1 ? 'unidad' : 'unidades'}';
}

// ── Las piezas ───────────────────────────────────────────────

class _Error extends StatelessWidget {
  const _Error(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: _rojoVelo, borderRadius: BorderRadius.circular(14)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.error_outline, size: 20, color: _rojo),
            const SizedBox(width: 8),
            Expanded(child: Text(texto, style: TextStyle(fontSize: 14, height: 1.35, fontWeight: FontWeight.w600, color: _rojo))),
          ],
        ),
      );
}

class _Campo extends StatelessWidget {
  const _Campo({required this.etiqueta, required this.child});

  final String etiqueta;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(padding: const EdgeInsets.only(left: 4, bottom: 6), child: Text(etiqueta, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _tinta2))),
            child,
          ],
        ),
      );
}

/// Una elección grande (la ubicación, el proveedor): lo elegido, o qué falta, y su error debajo.
class _Eleccion extends StatelessWidget {
  const _Eleccion({super.key, required this.icono, required this.etiqueta, required this.valor, required this.pista, required this.alTocar, this.detalle, this.error});

  final IconData icono;
  final String etiqueta;
  final String? valor;
  final String? detalle;
  final String pista;
  final String? error;
  final VoidCallback? alTocar;

  @override
  Widget build(BuildContext context) {
    final hay = valor != null && valor!.isNotEmpty;
    final mal = error != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: _papel,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: alTocar,
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: mal ? _rojo : _linea, width: mal ? 1.5 : 1)),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(color: hay ? _acentoVelo : _hueco, borderRadius: BorderRadius.circular(12)),
                    child: Icon(icono, color: hay ? _acento : _gris),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(etiqueta, style: TextStyle(fontSize: 13, color: _gris)),
                        Text(hay ? valor! : pista, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: hay ? _tinta : _tinta2)),
                        if (hay && detalle != null && detalle!.isNotEmpty) Text(detalle!, style: TextStyle(fontSize: 13, color: _gris)),
                      ],
                    ),
                  ),
                  if (alTocar != null) Icon(Icons.chevron_right, color: _gris),
                ],
              ),
            ),
          ),
        ),
        if (mal) Padding(padding: const EdgeInsets.only(top: 6, left: 6), child: Text(error!, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: _rojo))),
      ],
    );
  }
}

class _TarjetaLinea extends StatelessWidget {
  const _TarjetaLinea({required this.e, required this.i, required this.error, required this.alTocar});

  final CargaCompraEstado e;
  final int i;
  final String? error;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final l = e.lineas[i];
    final mal = error != null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: _papel,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          key: ValueKey('linea_$i'),
          borderRadius: BorderRadius.circular(18),
          onTap: alTocar,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: mal ? _rojo : _linea, width: mal ? 1.5 : 1)),
            child: Row(
              children: [
                FotoProducto(aTexto(l['foto']), lado: 52, nombre: aTexto(l['nombre'])),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(aTexto(l['nombre']), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _tinta)),
                      Text(aTexto(l['sku']), style: TextStyle(fontSize: 12.5, color: _gris)),
                      const SizedBox(height: 4),
                      Text(mal ? error! : _cuanto(l), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: mal ? _rojo : _acento, fontFeatures: _tabular)),
                    ],
                  ),
                ),
                Icon(Icons.edit_outlined, color: _gris, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// La hoja de un producto: cómo llegó (caja, bulto o unidad), cuántos, lo que trae cada uno y el total a la vista; los
/// litros y el peso de la ficha, plegados. Devuelve true si se quita.
class _EditorLinea extends StatefulWidget {
  const _EditorLinea({required this.e, required this.l, required this.nueva});

  final CargaCompraEstado e;
  final Map<String, dynamic> l;
  final bool nueva;

  @override
  State<_EditorLinea> createState() => _EditorLineaState();
}

class _EditorLineaState extends State<_EditorLinea> {
  Map<String, dynamic> get l => widget.l;
  late final _cajas = TextEditingController(text: enCaja(aNum(l['cajas'])));
  late final _uds = TextEditingController(text: aNum(l['uds']) > 1 ? enCaja(aNum(l['uds'])) : '');
  late final _litros = TextEditingController(text: enCaja(aNum(l['litros_u'])));
  late final _peso = TextEditingController(text: enCaja(aNum(l['peso_u'])));

  @override
  void dispose() {
    _cajas.dispose();
    _uds.dispose();
    _litros.dispose();
    _peso.dispose();
    super.dispose();
  }

  void _cambio() {
    widget.e.cambio();
    setState(() {});
  }

  void _empaque(String tipo) {
    if (tipo == aTexto(l['empaque'])) return;
    cambiarEmpaque(l, tipo);
    _cajas.text = enCaja(aNum(l['cajas']));
    _uds.text = aNum(l['uds']) > 1 ? enCaja(aNum(l['uds'])) : '';
    _cambio();
  }

  void _paso(int d) {
    final n = aNum(l['cajas']) + d;
    l['cajas'] = n < 1 ? 1 : n;
    _cajas.text = enCaja(aNum(l['cajas']));
    _cambio();
  }

  @override
  Widget build(BuildContext context) {
    final emp = aTexto(l['empaque']);
    final e = empaquesCarga[emp] ?? empaquesCarga['unidad']!;
    final sug = aMapa(l['sugeridas']);
    final falta = emp != 'unidad' && !(aNum(l['uds']) > 1);
    final total = unidadesDe(l);
    final campo = InputDecoration(
      filled: true,
      fillColor: _hueco,
      isDense: true,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: _linea)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: _linea)),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(18, 0, 18, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                FotoProducto(aTexto(l['foto']), lado: 48, nombre: aTexto(l['nombre'])),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(aTexto(l['nombre']), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _tinta)),
                      Text('${aTexto(l['sku'])}${widget.nueva ? ' · recién agregado' : ''}', style: TextStyle(fontSize: 13, color: _gris)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text('¿Cómo llegó?', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _tinta2)),
            const SizedBox(height: 6),
            SegmentedButton<String>(
              key: const ValueKey('empaque'),
              showSelectedIcon: false,
              segments: [
                // Bulto o unidad (los del servidor, `LineaCompra::EMPAQUES`); el bulto viejo solo si la línea ya lo trae.
                for (final k in empaquesAOfrecer(aMapa(widget.e.inicio?['empaques']), emp).keys)
                  ButtonSegment(
                    value: k,
                    label: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(widget.e.nombreEmpaque(k)),
                        Text(k == 'unidad' ? 'sueltas' : (aNum(sug[k]) > 1 ? 'de ${cantCompra(aNum(sug[k]))}' : ' '), style: const TextStyle(fontSize: 11)),
                      ],
                    ),
                  ),
              ],
              selected: {emp},
              onSelectionChanged: (s) => _empaque(s.first),
            ),
            const SizedBox(height: 14),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(emp == 'unidad' ? 'Cuántas unidades' : 'Cuántos ${e.$2}', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: _tinta2)),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          IconButton.outlined(key: const ValueKey('menos'), tooltip: 'Uno menos', onPressed: () => _paso(-1), icon: const Icon(Icons.remove)),
                          const SizedBox(width: 6),
                          Expanded(
                            child: TextField(
                              key: const ValueKey('cajas'),
                              controller: _cajas,
                              textAlign: TextAlign.center,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _tinta, fontFeatures: _tabular),
                              decoration: campo,
                              onChanged: (t) {
                                l['cajas'] = numCompra(t);
                                _cambio();
                              },
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton.outlined(key: const ValueKey('mas'), tooltip: 'Uno más', onPressed: () => _paso(1), icon: const Icon(Icons.add)),
                        ],
                      ),
                    ],
                  ),
                ),
                if (emp != 'unidad') ...[
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 112,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Unidades por ${e.$1}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: _tinta2)),
                        const SizedBox(height: 6),
                        TextField(
                          key: const ValueKey('uds'),
                          controller: _uds,
                          textAlign: TextAlign.center,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _tinta, fontFeatures: _tabular),
                          decoration: campo.copyWith(
                            hintText: '¿Cuántas?',
                            enabledBorder: falta ? OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: _rojo, width: 1.5)) : null,
                          ),
                          onChanged: (t) {
                            l['uds'] = numCompra(t);
                            _cambio();
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 14),
            // El total a la vista, como la web.
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(color: falta || !(aNum(l['cajas']) > 0) ? _rojoVelo : _acentoVelo, borderRadius: BorderRadius.circular(14)),
              child: falta
                  ? Text('Escribe cuántas unidades trae ${e.$3}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _rojo))
                  : Row(
                      children: [
                        Expanded(
                          child: Text(emp == 'unidad' ? 'Llegaron' : '${cantCompra(aNum(l['cajas']))} ${aNum(l['cajas']) == 1 ? e.$1 : e.$2} × ${cantCompra(aNum(l['uds']))} =',
                              style: TextStyle(fontSize: 15, color: _tinta2, fontFeatures: _tabular)),
                        ),
                        Text('${cantCompra(total)} ${total == 1 ? 'unidad' : 'unidades'}', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: _acento, fontFeatures: _tabular)),
                      ],
                    ),
            ),
            Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text('Litros y peso por unidad', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _tinta2)),
                subtitle: Text(
                  [if (aNum(l['litros_u']) > 0) '${cantCompra(aNum(l['litros_u']))} L', if (aNum(l['peso_u']) > 0) '${cantCompra(aNum(l['peso_u']))} kg'].join(' · '),
                  style: TextStyle(fontSize: 13, color: _gris),
                ),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _litros,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: campo.copyWith(labelText: 'Litros c/u'),
                          onChanged: (t) {
                            l['litros_u'] = numCompra(t);
                            _cambio();
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _peso,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: campo.copyWith(labelText: 'Peso c/u (kg)'),
                          onChanged: (t) {
                            l['peso_u'] = numCompra(t);
                            _cambio();
                          },
                        ),
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 6, bottom: 4),
                    child: Text('Ya vienen de la ficha del producto. Cámbialos solo si la etiqueta dice otra cosa.', style: TextStyle(fontSize: 13, color: _gris)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 50,
                    child: OutlinedButton(
                      key: const ValueKey('quitar_linea'),
                      onPressed: () => Navigator.of(context).pop(true),
                      style: OutlinedButton.styleFrom(foregroundColor: _rojo, side: BorderSide(color: _rojo.withValues(alpha: 0.5), width: 1.5), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                      child: const Text('Quitar', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: SizedBox(
                    height: 50,
                    child: FilledButton(
                      key: const ValueKey('linea_lista'),
                      onPressed: () {
                        if (!(aNum(l['cajas']) > 0)) {
                          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Falta cuántos llegaron.')));
                          return;
                        }
                        Navigator.of(context).pop(false);
                      },
                      style: FilledButton.styleFrom(backgroundColor: _acento, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                      child: const Text('Listo', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// La hoja de las ubicaciones: con más de 5, con buscador (como la web).
class _HojaUbicaciones extends StatefulWidget {
  const _HojaUbicaciones({required this.ubicaciones, required this.actual});

  final List<Map<String, dynamic>> ubicaciones;
  final int? actual;

  @override
  State<_HojaUbicaciones> createState() => _HojaUbicacionesState();
}

class _HojaUbicacionesState extends State<_HojaUbicaciones> {
  final _buscar = TextEditingController();

  @override
  void dispose() {
    _buscar.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = _buscar.text.trim().toLowerCase();
    final vistas = widget.ubicaciones.where((u) => q.isEmpty || aTexto(u['nombre']).toLowerCase().contains(q)).toList();
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * (widget.ubicaciones.length > 5 ? 0.78 : 0.5),
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
              child: Text('¿Dónde llegó?', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: _tinta)),
            ),
            if (widget.ubicaciones.length > 5)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: TextField(
                  controller: _buscar,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    hintText: 'Buscar la ubicación',
                    isDense: true,
                    filled: true,
                    fillColor: _hueco,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                  ),
                ),
              ),
            Expanded(
              child: ListView(
                children: [
                  for (final u in vistas)
                    ListTile(
                      key: ValueKey('ubicacion_${aInt(u['id'])}'),
                      title: Text(aTexto(u['nombre']), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: _tinta)),
                      trailing: aInt(u['id']) == widget.actual ? Icon(Icons.check, color: _acento) : null,
                      onTap: () => Navigator.of(context).pop(aInt(u['id'])),
                    ),
                  if (vistas.isEmpty) Padding(padding: const EdgeInsets.all(24), child: Text('Ninguna con ese nombre.', textAlign: TextAlign.center, style: TextStyle(color: _gris))),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Un buscador en una hoja (proveedores, productos): desde 2 letras, con los resultados del servidor.
class _HojaBuscar extends StatefulWidget {
  const _HojaBuscar({required this.titulo, required this.pista, required this.buscar, required this.fila});

  final String titulo;
  final String pista;
  final Future<List<Map<String, dynamic>>> Function(String q) buscar;
  final Widget Function(Map<String, dynamic> x, int i) fila;

  @override
  State<_HojaBuscar> createState() => _HojaBuscarState();
}

class _HojaBuscarState extends State<_HojaBuscar> {
  final _q = TextEditingController();
  Timer? _demora;
  List<Map<String, dynamic>> _res = const [];
  bool _buscando = false;
  String? _error;
  int _vez = 0;

  @override
  void dispose() {
    _demora?.cancel();
    _q.dispose();
    super.dispose();
  }

  void _alEscribir(String t) {
    _demora?.cancel();
    setState(() {});
    if (t.trim().length < 2) {
      setState(() => _res = const []);
      return;
    }
    _demora = Timer(const Duration(milliseconds: 300), () => _ir(t));
  }

  Future<void> _ir(String t) async {
    final vez = ++_vez;
    setState(() {
      _buscando = true;
      _error = null;
    });
    try {
      final r = await widget.buscar(t);
      if (!mounted || vez != _vez) return;
      setState(() => _res = r);
    } on ApiError catch (e) {
      if (!mounted || vez != _vez) return;
      setState(() => _error = e.sinRed ? '${e.avisoCorto}.' : e.mensaje);
    }
    if (mounted && vez == _vez) setState(() => _buscando = false);
  }

  @override
  Widget build(BuildContext context) {
    final corto = _q.text.trim().length < 2;
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.86,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
              child: Text(widget.titulo, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: _tinta)),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: TextField(
                key: const ValueKey('buscar_hoja'),
                controller: _q,
                autofocus: true,
                onChanged: _alEscribir,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _buscando ? const Padding(padding: EdgeInsets.all(14), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))) : null,
                  hintText: widget.pista,
                  filled: true,
                  fillColor: _hueco,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: _error != null
                  ? Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: _rojo)))
                  : corto
                      ? Padding(padding: const EdgeInsets.all(24), child: Text('Escribe al menos 2 letras.', textAlign: TextAlign.center, style: TextStyle(color: _gris)))
                      : _res.isEmpty && !_buscando
                          ? Padding(padding: const EdgeInsets.all(24), child: Text('Nada con «${_q.text.trim()}».', textAlign: TextAlign.center, style: TextStyle(color: _gris)))
                          : ListView.builder(
                              itemCount: _res.length,
                              itemBuilder: (_, i) => InkWell(
                                key: ValueKey('resultado_$i'),
                                onTap: () => Navigator.of(context).pop(_res[i]),
                                child: widget.fila(_res[i], i),
                              ),
                            ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Los archivos de un grupo (la factura, o las fotos de la mercancía): las miniaturas con su ✕, cuántos van y cómo
/// agregar más.
class _Archivos extends StatelessWidget {
  const _Archivos({
    required this.titulo,
    required this.ayuda,
    required this.archivos,
    required this.maximo,
    required this.error,
    required this.acciones,
    required this.alQuitar,
    required this.alVer,
  });

  final String titulo;
  final String ayuda;
  final List<ArchivoCarga> archivos;
  final int maximo;
  final String? error;
  final List<(String clave, IconData icono, String texto, VoidCallback alTocar)> acciones;
  final void Function(ArchivoCarga) alQuitar;
  final void Function(ArchivoCarga) alVer;

  @override
  Widget build(BuildContext context) {
    final mal = error != null;
    final lleno = archivos.length >= maximo;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: _papel, borderRadius: BorderRadius.circular(22), border: Border.all(color: mal ? _rojo : _linea, width: mal ? 1.5 : 1)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(titulo, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _tinta))),
              Text('${archivos.length} de $maximo', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: archivos.isEmpty ? _gris : _acento, fontFeatures: _tabular)),
            ],
          ),
          Padding(padding: const EdgeInsets.only(top: 2, bottom: 10), child: Text(ayuda, style: TextStyle(fontSize: 13.5, color: _gris))),
          if (archivos.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final a in archivos)
                    SizedBox(
                      width: 76,
                      height: 76,
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: GestureDetector(
                              onTap: () => alVer(a),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: a.esImagen
                                    ? Image.file(a.archivo, fit: BoxFit.cover, cacheWidth: 228, errorBuilder: (_, __, ___) => ColoredBox(color: _hueco))
                                    : Container(
                                        color: _hueco,
                                        alignment: Alignment.center,
                                        child: Column(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            Icon(Icons.picture_as_pdf_outlined, color: _rojo),
                                            Text(a.ext.toUpperCase(), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: _tinta2)),
                                          ],
                                        ),
                                      ),
                              ),
                            ),
                          ),
                          Positioned(
                            top: 2,
                            right: 2,
                            child: Material(
                              color: Colors.black54,
                              shape: const CircleBorder(),
                              child: InkWell(
                                customBorder: const CircleBorder(),
                                onTap: () => alQuitar(a),
                                child: const Padding(padding: EdgeInsets.all(4), child: Icon(Icons.close, size: 16, color: Colors.white)),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          if (mal) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(error!, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: _rojo))),
          Row(
            children: [
              for (var i = 0; i < acciones.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: SizedBox(
                    height: 48,
                    child: OutlinedButton.icon(
                      key: ValueKey(acciones[i].$1),
                      onPressed: lleno ? null : acciones[i].$4,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _acento,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        side: BorderSide(color: lleno ? _linea : _acento.withValues(alpha: 0.5), width: 1.5),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      icon: Icon(acciones[i].$2, size: 19),
                      label: FittedBox(child: Text(acciones[i].$3, style: const TextStyle(fontWeight: FontWeight.w700))),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// Una tarjeta del paso «Revisar», con su «Cambiar» que lleva al paso.
class _Resumen extends StatelessWidget {
  const _Resumen({required this.titulo, required this.alCambiar, required this.filas, this.pie});

  final String titulo;
  final VoidCallback alCambiar;
  final List<(String, String)> filas;
  final String? pie;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 12),
      decoration: BoxDecoration(color: _papel, borderRadius: BorderRadius.circular(20), border: Border.all(color: _linea)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(titulo, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _tinta))),
              TextButton(onPressed: alCambiar, child: const Text('Cambiar')),
            ],
          ),
          for (final f in filas)
            Padding(
              padding: const EdgeInsets.only(bottom: 6, right: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 5, child: Text(f.$1, style: TextStyle(fontSize: 14, color: _gris))),
                  const SizedBox(width: 8),
                  Expanded(flex: 6, child: Text(f.$2, textAlign: TextAlign.right, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _tinta, fontFeatures: _tabular))),
                ],
              ),
            ),
          if (pie != null) Padding(padding: const EdgeInsets.only(top: 4, right: 6), child: Text(pie!, textAlign: TextAlign.right, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: _acento))),
        ],
      ),
    );
  }
}

/// La enviada: el número, que llega al grupo, y «Listo» u «Hacer otra solicitud».
class _Enviada extends StatelessWidget {
  const _Enviada({required this.e, required this.alListo, required this.alOtra});

  final CargaCompraEstado e;
  final VoidCallback alListo;
  final VoidCallback alOtra;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.85, end: 1),
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutBack,
            builder: (_, v, hijo) => Transform.scale(scale: v, child: hijo),
            child: Container(
              width: 88,
              height: 88,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: _acentoVelo, shape: BoxShape.circle),
              child: Icon(Icons.check_rounded, size: 52, color: _acento),
            ),
          ),
          const SizedBox(height: 18),
          Text(e.mensajeEnviada, textAlign: TextAlign.center, style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, color: _tinta)),
          const SizedBox(height: 8),
          Text('Compras la verifica y la carga. Su ficha llega al grupo «Cargas de compra».', textAlign: TextAlign.center, style: TextStyle(fontSize: 15, height: 1.4, color: _gris)),
          const SizedBox(height: 26),
          SizedBox(
            height: 52,
            child: FilledButton(
              key: const ValueKey('carga_listo'),
              onPressed: alListo,
              style: FilledButton.styleFrom(backgroundColor: _acento, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
              child: const Text('Listo', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
          ),
          const SizedBox(height: 8),
          TextButton(key: const ValueKey('carga_otra'), onPressed: alOtra, child: const Text('Hacer otra solicitud')),
        ],
      ),
    );
  }
}
