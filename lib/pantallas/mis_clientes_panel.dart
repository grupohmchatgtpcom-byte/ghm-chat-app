import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../api/api.dart';
import '../config.dart' show apiBase;
import '../modelos/fichas.dart' show cantidad, fechaErp;
import '../modelos/mensaje.dart' show formatoMonto;
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/camara.dart';
import '../ui/ficha_comun.dart';
import '../ui/ficha_credito_cliente.dart';
import '../ui/ficha_tarjetas.dart' show porcentajeVe;
import '../ui/flujo_caja_ui.dart';
import '../ui/foto_producto.dart';
import '../ui/historia_factura.dart';
import 'cobro_mis.dart' show abrirFichaDeCobro, pctDeLineaFactura;
import 'visor_imagenes.dart';

/// Callback opcional para interceptar la descarga/exportación de PDF o Excel en pruebas.
typedef ExportarMisClientesFn = Future<String?> Function(
  Uri url,
  String nombreArchivo, {
  required bool excel,
});

/// Callback opcional para interceptar la selección de PDF/foto del expediente en pruebas.
typedef ElegirArchivoMisClientesFn = Future<({File archivo, String nombre})?> Function(
  String slot,
  bool esPdf,
);

/// Callback opcional para interceptar la exportación nativa en PDF A4 de la ficha de crédito.
typedef ExportarPdfFichaCreditoFn = Future<void> Function(
  Uint8List bytes,
  String nombreArchivo,
  bool compartir,
);

const _teal = Color(0xFF0F766E);
const _morado = Color(0xFF6D28D9);

const _prefijosDoc = ['V', 'J', 'E', 'G', 'P', 'C'];

const _docsDefecto = <String, Map<String, dynamic>>{
  'cedula': {'titulo': 'Cédula', 'ayuda': 'Cédula de identidad (PDF)', 'obligatorio': true},
  'rif': {'titulo': 'RIF', 'ayuda': 'Registro de Información Fiscal vigente (PDF)', 'obligatorio': true},
  'acta_constitutiva': {'titulo': 'Acta constitutiva', 'ayuda': 'Registro mercantil (PDF · opcional)', 'obligatorio': false},
};

const _fotosDefecto = <String, Map<String, dynamic>>{
  'foto_fachada': {'titulo': 'Fachada de frente', 'ayuda': 'Que se vea todo el local de frente', 'obligatorio': true},
  'foto_adentro': {'titulo': 'Adentro de la tienda', 'ayuda': 'Vista del interior del local', 'obligatorio': true},
  'foto_productos': {'titulo': 'Foto de los productos', 'ayuda': 'Exhibición y mercancía', 'obligatorio': true},
  'foto_calle_derecha': {'titulo': 'Afuera a la calle (derecha)', 'ayuda': 'Referencia hacia la derecha', 'obligatorio': true},
  'foto_calle_izquierda': {'titulo': 'Afuera a la calle (izquierda)', 'ayuda': 'Referencia hacia la izquierda', 'obligatorio': true},
};

String _dinero(dynamic n, String moneda) => '$moneda ${formatoMonto(aNum(n))}';

Future<void> _descargarYAbrir(
  BuildContext context,
  Api api,
  Uri url,
  String nombre, {
  required bool excel,
  ExportarMisClientesFn? custom,
}) async {
  final mensajero = ScaffoldMessenger.of(context);
  if (custom != null) {
    final err = await custom(url, nombre, excel: excel);
    if (err != null && context.mounted) avisoCorto(context, err, mal: true);
    return;
  }

  try {
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/$nombre');
    await api.descargar(url.toString(), f);
    final mime = excel
        ? 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
        : 'application/pdf';
    final r = await OpenFilex.open(f.path, type: mime);
    if (r.type == ResultType.noAppToOpen) {
      await SharePlus.instance.share(
        ShareParams(files: [XFile(f.path, mimeType: mime)], text: nombre),
      );
    } else if (r.type == ResultType.done) {
      mensajero.showSnackBar(
        SnackBar(
          content: Text('${excel ? 'Excel' : 'PDF'} listo: $nombre'),
          action: SnackBarAction(
            label: 'Compartir',
            onPressed: () => SharePlus.instance.share(
              ShareParams(files: [XFile(f.path, mimeType: mime)], text: nombre),
            ),
          ),
        ),
      );
    }
  } on ApiError catch (e) {
    if (context.mounted) {
      avisoCorto(context, e.sinRed ? '${e.avisoCorto}.' : e.mensaje, mal: true);
    }
  } catch (_) {
    if (context.mounted) {
      avisoCorto(context, 'No se pudo descargar el ${excel ? 'Excel' : 'PDF'}.', mal: true);
    }
  }
}

Future<({File archivo, String nombre})?> _elegirPdfCliente(BuildContext context) async {
  try {
    final res = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['pdf'], allowMultiple: false);
    final f = res?.files.singleOrNull;
    final ruta = f?.path;
    if (ruta == null || ruta.isEmpty) return null;
    return (
      archivo: File(ruta),
      nombre: (f?.name.isNotEmpty ?? false) ? f!.name : ruta.split(Platform.pathSeparator).last,
    );
  } on PlatformException {
    if (context.mounted) avisoCorto(context, 'No se pudo abrir el selector de archivos.', mal: true);
    return null;
  }
}

Future<({File archivo, String nombre})?> _elegirFotoCliente(BuildContext context, String titulo) async {
  final p = FcPaleta.of(context);
  final origen = await showModalBottomSheet<ImageSource>(
    context: context,
    showDragHandle: true,
    backgroundColor: p.card,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(titulo, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: p.label)),
            const SizedBox(height: 10),
            ListTile(
              leading: Icon(Icons.photo_camera_rounded, color: p.tint),
              title: Text('Tomar foto con la cámara', style: TextStyle(color: p.label, fontWeight: FontWeight.w600)),
              onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
            ),
            ListTile(
              leading: Icon(Icons.photo_library_rounded, color: p.tint),
              title: Text('Elegir de la galería', style: TextStyle(color: p.label, fontWeight: FontWeight.w600)),
              onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
            ),
          ],
        ),
      ),
    ),
  );
  if (origen == null) return null;
  try {
    final XFile? x;
    if (origen == ImageSource.camera) {
      if (!context.mounted) return null;
      x = await tomarFotoEnLaApp(context, lado: 1600, calidad: 72);
    } else {
      x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, maxHeight: 1600, imageQuality: 72);
    }
    if (x == null || x.path.isEmpty) return null;
    final nombre = x.name.isNotEmpty ? x.name : x.path.split(Platform.pathSeparator).last;
    return (archivo: File(x.path), nombre: nombre);
  } on PlatformException {
    if (context.mounted) avisoCorto(context, 'No se pudo abrir la cámara o la galería.', mal: true);
    return null;
  }
}

Map<String, Map<String, dynamic>> _normalizarSlots(dynamic raw, Map<String, Map<String, dynamic>> respaldo) {
  final m = aMapa(raw);
  if (m.isEmpty) return respaldo;
  return {for (final e in m.entries) e.key: aMapa(e.value)};
}

class _ReferenciaCtrl {
  _ReferenciaCtrl([Map<String, dynamic>? r])
      : marcas = TextEditingController(text: aTexto(r?['marcas'])),
        distribuidor = TextEditingController(text: aTexto(r?['distribuidor'])),
        telefono = TextEditingController(text: aTexto(r?['telefono'])),
        diasCredito = TextEditingController(text: aTexto(r?['dias_credito'])),
        promedioCompra = TextEditingController(text: aTexto(r?['promedio_compra']));

  final TextEditingController marcas;
  final TextEditingController distribuidor;
  final TextEditingController telefono;
  final TextEditingController diasCredito;
  final TextEditingController promedioCompra;

  bool get esValida => marcas.text.trim().isNotEmpty && distribuidor.text.trim().isNotEmpty;

  Map<String, dynamic> toJson() => {
        'marcas': marcas.text.trim(),
        'distribuidor': distribuidor.text.trim(),
        'telefono': telefono.text.trim(),
        'dias_credito': diasCredito.text.trim(),
        'promedio_compra': promedioCompra.text.trim(),
      };

  void dispose() {
    marcas.dispose();
    distribuidor.dispose();
    telefono.dispose();
    diasCredito.dispose();
    promedioCompra.dispose();
  }
}

/// Pastilla semántica estilo iOS con contraste >= 4.5:1 en modo claro y oscuro.
class _PastillaSemantica extends StatelessWidget {
  const _PastillaSemantica({
    required this.texto,
    required this.fondo,
    required this.letra,
    this.icono,
  });

  final String texto;
  final Color fondo;
  final Color letra;
  final IconData? icono;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: fondo,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icono != null) ...[
            Icon(icono, size: 13, color: letra),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              texto,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                height: 1.2,
                color: letra,
                fontFeatures: fcTabular,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// «Mis Clientes» en Mi panel de la app nativa (rediseñado con Apple HIG + `FcPaleta`):
/// cartera según `App\Cxc2\Alcance`, búsqueda primaria, barra rápida de alcances de 1 toque,
/// hoja unificada de filtros cruzados + ordenamiento, tokens activos descartables, KPIs Bento
/// con tipografía tabular, creación de clientes nuevos (sin ficha / con ficha), exportación
/// PDF/Excel y ficha completa con facturas interactivas (fotos, descuento, cobros → ficha de cobro)
/// y Ficha de crédito nativa idéntica a la herramienta (teléfono en texto plano, SIN botones
/// ni enlaces de Llamar o WhatsApp).
class MisClientesPanelPantalla extends StatefulWidget {
  const MisClientesPanelPantalla({
    super.key,
    required this.api,
    this.exportarArchivo,
    this.elegirArchivo,
    this.alExportarPdfFicha,
  });

  final Api api;
  final ExportarMisClientesFn? exportarArchivo;
  final ElegirArchivoMisClientesFn? elegirArchivo;
  final ExportarPdfFichaCreditoFn? alExportarPdfFicha;

  @override
  State<MisClientesPanelPantalla> createState() => _MisClientesPanelPantallaState();
}

class _MisClientesPanelPantallaState extends State<MisClientesPanelPantalla> {
  final TextEditingController _buscarCtrl = TextEditingController();
  Timer? _debounce;

  bool _cargandoInicio = true;
  bool _cargandoLista = false;
  bool _exportando = false;
  String? _error;

  String _moneda = r'$';
  int _diasAlerta = 30;
  String _filtroAlerta = 'vencidos_30';
  bool _mostrarVendedores = false;
  bool _puedeCrearCliente = false;
  bool _expedienteDisponible = false;
  bool _fichaCreditoDisponible = false;
  List<Map<String, dynamic>> _ubicaciones = [];
  Map<String, Map<String, dynamic>> _expedienteDocs = _docsDefecto;
  Map<String, Map<String, dynamic>> _expedienteFotos = _fotosDefecto;
  String _vendedorActualNombre = '';
  String _hoy = '';

  Map<String, String> _filtrosCatalogo = {};
  Map<String, Map<String, dynamic>> _sinVisitaCatalogo = {};
  Map<String, String> _ordenesCatalogo = {};
  List<Map<String, dynamic>> _vendedores = [];
  Map<String, String> _motivos = {};
  String _motivoAnalisisNombre = 'Análisis de CxC';
  Map<String, String> _resultados = {};

  // Estado activo
  List<String> _filtrosSel = ['con_deuda'];
  List<String> _sinVisitaSel = [];
  List<int> _vendedoresSel = [];
  String _orden = 'deuda';
  String _buscar = '';
  int _pagina = 1;
  int _paginas = 1;
  int _total = 0;

  List<Map<String, dynamic>> _clientes = [];
  Map<String, dynamic> _conteos = {};
  Map<String, dynamic>? _resumen;

  @override
  void initState() {
    super.initState();
    _cargarInicio();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _buscarCtrl.dispose();
    super.dispose();
  }

  Future<void> _cargarInicio() async {
    setState(() {
      _cargandoInicio = true;
      _error = null;
    });
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/mis-clientes/inicio'));
      if (!mounted) return;
      final fMap = aMapa(r['filtros']);
      final svMap = aMapa(r['sin_visita']);
      final oMap = aMapa(r['ordenes']);
      final motMap = aMapa(r['motivos']);
      final resMap = aMapa(r['resultados']);

      setState(() {
        _moneda = aTexto(r['moneda']).isNotEmpty ? aTexto(r['moneda']) : r'$';
        _diasAlerta = aInt(r['dias_alerta']) > 0 ? aInt(r['dias_alerta']) : 30;
        _filtroAlerta = aTexto(r['filtro_alerta']).isNotEmpty ? aTexto(r['filtro_alerta']) : 'vencidos_30';
        _mostrarVendedores = aBool(r['mostrar_vendedores']);
        _puedeCrearCliente = aBool(r['puede_crear_cliente']);
        _expedienteDisponible = aBool(r['expediente_disponible']);
        _fichaCreditoDisponible = aBool(r['ficha_credito_disponible']);
        _ubicaciones = aListaDeMapas(r['ubicaciones']);
        _expedienteDocs = _normalizarSlots(r['expediente_documentos'], _docsDefecto);
        _expedienteFotos = _normalizarSlots(r['expediente_fotos'], _fotosDefecto);
        _vendedorActualNombre = aTexto(r['vendedor_actual_nombre']);
        _hoy = aTexto(r['hoy']);
        _filtrosCatalogo = {for (final e in fMap.entries) e.key: aTexto(e.value)};
        _sinVisitaCatalogo = {for (final e in svMap.entries) e.key: aMapa(e.value)};
        _ordenesCatalogo = {for (final e in oMap.entries) e.key: aTexto(e.value)};
        _vendedores = aListaDeMapas(r['vendedores']);
        _motivos = {for (final e in motMap.entries) e.key: aTexto(e.value)};
        _motivoAnalisisNombre = aTexto(r['motivo_analisis_nombre']).isNotEmpty
            ? aTexto(r['motivo_analisis_nombre'])
            : 'Análisis de CxC';
        _resultados = {for (final e in resMap.entries) e.key: aTexto(e.value)};
        _cargandoInicio = false;
      });
      await _cargarDatos(reiniciar: true);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _cargandoInicio = false;
        _error = e.status == 403 ? 'Tu cuenta no tiene acceso a Mis Clientes.' : e.mensaje;
      });
    }
  }

  Map<String, String> _queryParams({bool incluirPag = true}) {
    final q = <String, String>{'orden': _orden};
    if (_buscar.trim().isNotEmpty) q['buscar'] = _buscar.trim();
    if (incluirPag) {
      q['pagina'] = '$_pagina';
      q['por_pagina'] = '40';
    }
    return q;
  }

  Uri _construirUri(String ruta, {bool incluirPag = true}) {
    final base = Uri.parse('$apiBase$ruta');
    final params = <String, List<String>>{};
    for (final f in _filtrosSel) {
      params.putIfAbsent('filtro[]', () => []).add(f);
    }
    for (final sv in _sinVisitaSel) {
      params.putIfAbsent('sin_visita[]', () => []).add(sv);
    }
    for (final v in _vendedoresSel) {
      params.putIfAbsent('vendedor[]', () => []).add('$v');
    }
    _queryParams(incluirPag: incluirPag).forEach((k, v) {
      params[k] = [v];
    });
    final qs = params.entries
        .expand((e) => e.value.map((v) => '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(v)}'))
        .join('&');
    return Uri.parse('${base.toString()}?$qs');
  }

  Future<void> _cargarDatos({bool reiniciar = false}) async {
    if (_cargandoLista) return;
    if (reiniciar) _pagina = 1;
    setState(() {
      _cargandoLista = true;
      _error = null;
    });
    try {
      final uri = _construirUri('/mi-panel/mis-clientes/datos');
      final ruta = uri.toString().replaceFirst(apiBase, '');
      final r = exigirExito(await widget.api.get(ruta));
      if (!mounted) return;
      final nuevos = aListaDeMapas(r['clientes']);
      setState(() {
        _total = aInt(r['total']);
        _pagina = aInt(r['pagina']) > 0 ? aInt(r['pagina']) : 1;
        _paginas = aInt(r['paginas']) > 0 ? aInt(r['paginas']) : 1;
        _conteos = aMapa(r['conteos']);
        _resumen = r['resumen'] is Map<String, dynamic> ? r['resumen'] as Map<String, dynamic> : null;
        _clientes = reiniciar ? nuevos : [..._clientes, ...nuevos];
        _cargandoLista = false;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _cargandoLista = false;
        _error = e.mensaje;
      });
    }
  }

  Future<void> _exportar({required bool excel}) async {
    if (_exportando) return;
    setState(() => _exportando = true);
    final url = _construirUri('/mi-panel/mis-clientes/exportar/${excel ? 'excel' : 'pdf'}', incluirPag: false);
    final nombre = 'mis_clientes.${excel ? 'xlsx' : 'pdf'}';
    await _descargarYAbrir(
      context,
      widget.api,
      url,
      nombre,
      excel: excel,
      custom: widget.exportarArchivo,
    );
    if (mounted) setState(() => _exportando = false);
  }

  int get _conteoFiltrosAvanzados {
    final fExtra = _filtrosSel.where((e) => e != 'todos').toList();
    return (fExtra.length > 1 ? fExtra.length : 0) + _sinVisitaSel.length + _vendedoresSel.length;
  }

  bool get _hayFiltrosActivos =>
      _buscar.trim().isNotEmpty ||
      _sinVisitaSel.isNotEmpty ||
      _vendedoresSel.isNotEmpty ||
      _orden != 'deuda' ||
      !(_filtrosSel.length == 1 && _filtrosSel.first == 'todos');

  void _seleccionarAlcanceRapido(String clave) {
    setState(() {
      if (clave == 'todos') {
        _filtrosSel = ['todos'];
      } else if (_filtrosSel.length == 1 && _filtrosSel.first == clave) {
        _filtrosSel = ['todos'];
      } else {
        _filtrosSel = [clave];
      }
    });
    _cargarDatos(reiniciar: true);
  }

  /// Hoja unificada Apple HIG para combinar filtros de Estado, Documentación,
  /// Tiempo sin visita, Vendedor (con buscador) y Orden en un solo gesto.
  Future<void> _abrirHojaFiltrosUnificada() async {
    final p = FcPaleta.of(context);
    var tempFiltros = Set<String>.from(_filtrosSel.where((e) => e != 'todos'));
    var tempSinVisita = Set<String>.from(_sinVisitaSel);
    var tempVendedores = Set<int>.from(_vendedoresSel);
    var tempOrden = _orden;
    var qVend = '';
    final svConteos = aMapa(_conteos['sin_visita']);

    final aplicar = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: p.card,
      builder: (hoja) => StatefulBuilder(
        builder: (ctx, setH) {
          final pH = FcPaleta.of(ctx);
          final vendFiltrados = qVend.trim().isEmpty
              ? _vendedores
              : _vendedores
                  .where((v) => aTexto(v['nombre']).toLowerCase().contains(qVend.trim().toLowerCase()))
                  .toList();
          final totalActivos = tempFiltros.length + tempSinVisita.length + tempVendedores.length;

          return ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(hoja).height * 0.88),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 12, 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            totalActivos > 0 ? 'Filtros y orden ($totalActivos)' : 'Filtros y orden',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pH.label),
                          ),
                        ),
                        TextButton(
                          onPressed: () => setH(() {
                            tempFiltros.clear();
                            tempSinVisita.clear();
                            tempVendedores.clear();
                            tempOrden = 'deuda';
                          }),
                          child: Text('Restablecer', style: TextStyle(fontWeight: FontWeight.w700, color: pH.tint)),
                        ),
                        IconButton(
                          tooltip: 'Cerrar',
                          onPressed: () => Navigator.of(hoja).pop(false),
                          icon: Icon(Icons.close_rounded, color: pH.label2),
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 1, thickness: 0.75, color: pH.sep),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
                      children: [
                        if (_ordenesCatalogo.isNotEmpty) ...[
                          _tituloSeccionHoja('ORDENAR CARTERA POR', pH),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final e in _ordenesCatalogo.entries)
                                _PastillaSeleccionHoja(
                                  texto: e.value,
                                  activa: tempOrden == e.key,
                                  icono: tempOrden == e.key ? Icons.check_rounded : Icons.swap_vert_rounded,
                                  onTap: () => setH(() => tempOrden = e.key),
                                ),
                            ],
                          ),
                          const SizedBox(height: 18),
                        ],
                        _tituloSeccionHoja('ESTADO, COBRANZA Y DOCUMENTACIÓN', pH, subtitulo: 'Puedes combinar varios'),
                        const SizedBox(height: 8),
                        Container(
                          decoration: BoxDecoration(
                            color: pH.bg,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: pH.sep, width: 0.75),
                          ),
                          child: Column(
                            children: [
                              _filaCheckHoja(
                                p: pH,
                                titulo: _filtrosCatalogo['todos'] ?? 'Todos los clientes',
                                conteo: _conteos.containsKey('todos') ? aInt(_conteos['todos']) : null,
                                activa: tempFiltros.isEmpty,
                                alCambiar: (_) => setH(tempFiltros.clear),
                              ),
                              for (final e in _filtrosCatalogo.entries.where((x) => x.key != 'todos')) ...[
                                Divider(height: 1, thickness: 0.6, indent: 16, color: pH.sep),
                                _filaCheckHoja(
                                  p: pH,
                                  titulo: e.value,
                                  conteo: _conteos.containsKey(e.key) ? aInt(_conteos[e.key]) : null,
                                  activa: tempFiltros.contains(e.key),
                                  alCambiar: (v) => setH(() {
                                    if (v) {
                                      tempFiltros.add(e.key);
                                    } else {
                                      tempFiltros.remove(e.key);
                                    }
                                  }),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (_sinVisitaCatalogo.isNotEmpty) ...[
                          const SizedBox(height: 18),
                          _tituloSeccionHoja('TIEMPO SIN VISITA', pH),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final e in _sinVisitaCatalogo.entries)
                                _PastillaSeleccionHoja(
                                  texto: svConteos.containsKey(e.key)
                                      ? '${aTexto(e.value['etiqueta'])} (${aInt(svConteos[e.key])})'
                                      : aTexto(e.value['etiqueta']),
                                  activa: tempSinVisita.contains(e.key),
                                  onTap: () => setH(() {
                                    if (tempSinVisita.contains(e.key)) {
                                      tempSinVisita.remove(e.key);
                                    } else {
                                      tempSinVisita.add(e.key);
                                    }
                                  }),
                                ),
                            ],
                          ),
                        ],
                        if (_mostrarVendedores && _vendedores.isNotEmpty) ...[
                          const SizedBox(height: 18),
                          _tituloSeccionHoja('VENDEDOR ASIGNADO', pH),
                          const SizedBox(height: 8),
                          if (_vendedores.length > 4) ...[
                            TextField(
                              decoration: InputDecoration(
                                hintText: 'Filtrar vendedor…',
                                prefixIcon: Icon(Icons.search_rounded, size: 19, color: pH.label2),
                                isDense: true,
                                filled: true,
                                fillColor: pH.fill,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(11),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                              style: TextStyle(fontSize: 14, color: pH.label),
                              onChanged: (v) => setH(() => qVend = v),
                            ),
                            const SizedBox(height: 8),
                          ],
                          Container(
                            decoration: BoxDecoration(
                              color: pH.bg,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: pH.sep, width: 0.75),
                            ),
                            child: Column(
                              children: [
                                for (var i = 0; i < vendFiltrados.length; i++) ...[
                                  if (i > 0) Divider(height: 1, thickness: 0.6, indent: 16, color: pH.sep),
                                  Builder(
                                    builder: (_) {
                                      final vid = aInt(vendFiltrados[i]['id']);
                                      return _filaCheckHoja(
                                        p: pH,
                                        titulo: aTexto(vendFiltrados[i]['nombre']),
                                        conteo: aInt(vendFiltrados[i]['clientes']),
                                        activa: tempVendedores.contains(vid),
                                        alCambiar: (v) => setH(() {
                                          if (v) {
                                            tempVendedores.add(vid);
                                          } else {
                                            tempVendedores.remove(vid);
                                          }
                                        }),
                                      );
                                    },
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  Divider(height: 1, thickness: 0.75, color: pH.sep),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        key: const ValueKey('mc_hoja_aplicar_filtros'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                          backgroundColor: pH.tint,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        onPressed: () => Navigator.of(hoja).pop(true),
                        child: Text(
                          totalActivos > 0 ? 'Aplicar filtros ($totalActivos)' : 'Ver cartera',
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    if (aplicar == true) {
      setState(() {
        _filtrosSel = tempFiltros.isEmpty ? ['todos'] : tempFiltros.toList();
        _sinVisitaSel = tempSinVisita.toList();
        _vendedoresSel = tempVendedores.toList();
        _orden = tempOrden;
      });
      _cargarDatos(reiniciar: true);
    }
  }

  Widget _tituloSeccionHoja(String titulo, FcPaleta p, {String? subtitulo}) {
    return Row(
      children: [
        Expanded(
          child: Text(
            titulo,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.4, color: p.label2),
          ),
        ),
        if (subtitulo != null)
          Text(subtitulo, style: TextStyle(fontSize: 12, color: p.label2)),
      ],
    );
  }

  Widget _filaCheckHoja({
    required FcPaleta p,
    required String titulo,
    required bool activa,
    required ValueChanged<bool> alCambiar,
    int? conteo,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => alCambiar(!activa),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 46),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Icon(
                activa ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                size: 21,
                color: activa ? p.tint : p.label3,
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  titulo,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: activa ? FontWeight.w700 : FontWeight.w500,
                    color: p.label,
                  ),
                ),
              ),
              if (conteo != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: activa ? p.tintSoft : p.fill,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '$conteo',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: activa ? p.tint : p.label2,
                      fontFeatures: fcTabular,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _abrirOrden() async {
    final p = FcPaleta.of(context);
    final elegido = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: p.card,
      builder: (hoja) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
              child: Text('Ordenar por', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: p.label)),
            ),
            Divider(height: 1, thickness: 0.75, color: p.sep),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: _ordenesCatalogo.entries
                    .map(
                      (e) => ListTile(
                        minTileHeight: 48,
                        title: Text(
                          e.value,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: e.key == _orden ? FontWeight.w700 : FontWeight.w500,
                            color: p.label,
                          ),
                        ),
                        trailing: e.key == _orden ? Icon(Icons.check_rounded, color: p.tint) : null,
                        onTap: () => Navigator.of(hoja).pop(e.key),
                      ),
                    )
                    .toList(),
              ),
            ),
          ],
        ),
      ),
    );
    if (elegido != null && elegido != _orden) {
      setState(() => _orden = elegido);
      _cargarDatos(reiniciar: true);
    }
  }

  void _limpiarTodo() {
    _buscarCtrl.clear();
    setState(() {
      _filtrosSel = ['todos'];
      _sinVisitaSel = [];
      _vendedoresSel = [];
      _orden = 'deuda';
      _buscar = '';
    });
    _cargarDatos(reiniciar: true);
  }

  Future<void> _abrirNuevoCliente() async {
    final creado = await Navigator.of(context).push<bool>(MaterialPageRoute<bool>(
      builder: (_) => NuevoClienteMisClientesPantalla(
        api: widget.api,
        ubicaciones: _ubicaciones,
        expedienteDisponible: _expedienteDisponible,
        fichaCreditoDisponible: _fichaCreditoDisponible,
        expedienteDocs: _expedienteDocs,
        expedienteFotos: _expedienteFotos,
        vendedorActualNombre: _vendedorActualNombre,
        hoy: _hoy,
        elegirArchivo: widget.elegirArchivo,
      ),
    ));
    if (creado == true && mounted) {
      _cargarDatos(reiniciar: true);
    }
  }

  Future<void> _abrirFicha(int id, String nombre) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => FichaMisClientesPantalla(
        api: widget.api,
        clienteId: id,
        nombreInicial: nombre,
        moneda: _moneda,
        motivos: _motivos,
        motivoAnalisisNombre: _motivoAnalisisNombre,
        resultados: _resultados,
        hoy: _hoy,
        exportarArchivo: widget.exportarArchivo,
        elegirArchivo: widget.elegirArchivo,
        alExportarPdfFicha: widget.alExportarPdfFicha,
      ),
    ));
    if (mounted) _cargarDatos(reiniciar: true);
  }

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    final vencidos30 = aInt(_conteos[_filtroAlerta]);
    final muestraAlerta = vencidos30 > 0 && !_filtrosSel.contains(_filtroAlerta);

    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        title: Text(
          'Mis Clientes',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, letterSpacing: -0.3, color: p.label),
        ),
        backgroundColor: p.bg,
        surfaceTintColor: Colors.transparent,
        foregroundColor: p.label,
        elevation: 0,
        actions: [
          IconButton(
            key: const ValueKey('mc_btn_pdf'),
            tooltip: 'Exportar cartera en PDF',
            onPressed: _exportando || _cargandoInicio ? null : () => _exportar(excel: false),
            icon: Icon(Icons.picture_as_pdf_rounded, color: p.redInk),
          ),
          IconButton(
            key: const ValueKey('mc_btn_excel'),
            tooltip: 'Exportar cartera en Excel',
            onPressed: _exportando || _cargandoInicio ? null : () => _exportar(excel: true),
            icon: Icon(Icons.table_chart_outlined, color: p.greenInk),
          ),
          const SizedBox(width: 4),
        ],
        bottom: (_cargandoLista || _exportando)
            ? PreferredSize(
                preferredSize: const Size.fromHeight(2),
                child: LinearProgressIndicator(minHeight: 2, color: p.tint),
              )
            : null,
      ),
      floatingActionButton: (_puedeCrearCliente && !_cargandoInicio && _error == null)
          ? FloatingActionButton.extended(
              key: const ValueKey('mc_btn_nuevo'),
              backgroundColor: p.tint,
              foregroundColor: Colors.white,
              elevation: 3,
              onPressed: _abrirNuevoCliente,
              icon: const Icon(Icons.person_add_alt_1_rounded, size: 20),
              label: const Text('Nuevo', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
            )
          : null,
      body: _cargandoInicio
          ? const CargandoFicha()
          : _error != null && _clientes.isEmpty
              ? CargandoFicha(error: _error, alReintentar: _cargarInicio)
              : RefreshIndicator(
                  color: p.tint,
                  onRefresh: () => _cargarDatos(reiniciar: true),
                  child: ListView(
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: EdgeInsets.fromLTRB(16, 8, 16, _puedeCrearCliente ? 96 : 32),
                    children: [
                      _construirFiltros(p),
                      if (muestraAlerta) _construirAlerta(vencidos30, p),
                      if (_resumen != null) _construirKpis(_resumen!, p),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 10, 4, 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '$_total ${_total == 1 ? 'CLIENTE EN CARTERA' : 'CLIENTES EN CARTERA'}',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.45,
                                  color: p.label2,
                                  fontFeatures: fcTabular,
                                ),
                              ),
                            ),
                            if (_paginas > 1)
                              Text(
                                'Pág. $_pagina/$_paginas',
                                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.label2, fontFeatures: fcTabular),
                              ),
                          ],
                        ),
                      ),
                      if (_clientes.isEmpty)
                        FcGrupo(
                          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 30),
                          child: Column(
                            children: [
                              Icon(Icons.people_outline_rounded, size: 38, color: p.label3),
                              const SizedBox(height: 10),
                              Text(
                                'Ningún cliente coincide con estos filtros',
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: p.label),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Prueba limpiando la búsqueda o cambiando el alcance rápido.',
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 13.5, color: p.label2),
                              ),
                              if (_hayFiltrosActivos) ...[
                                const SizedBox(height: 14),
                                OutlinedButton.icon(
                                  onPressed: _limpiarTodo,
                                  icon: const Icon(Icons.restart_alt_rounded, size: 18),
                                  label: const Text('Ver todos los clientes'),
                                ),
                              ],
                            ],
                          ),
                        )
                      else
                        ..._clientes.map((c) => _tarjetaCliente(c, p)),
                      if (_pagina < _paginas)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(46),
                              foregroundColor: p.tint,
                              side: BorderSide(color: p.sep),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                            ),
                            onPressed: _cargandoLista
                                ? null
                                : () {
                                    _pagina++;
                                    _cargarDatos(reiniciar: false);
                                  },
                            child: Text(
                              _cargandoLista ? 'Cargando…' : 'Cargar más clientes',
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
    );
  }

  List<({String id, String label, Key? key, Color? acento})> _alcancesRapidos(FcPaleta p) {
    final lista = <({String id, String label, Key? key, Color? acento})>[];
    void agregar(String id, String respaldo, {Key? key, Color? acento, bool condicion = true}) {
      if (!condicion) return;
      if (_filtrosCatalogo.isNotEmpty && !_filtrosCatalogo.containsKey(id) && id != 'todos') return;
      final base = _filtrosCatalogo[id] ?? respaldo;
      final cnt = _conteos.containsKey(id) ? aInt(_conteos[id]) : null;
      lista.add((
        id: id,
        label: cnt != null ? '$base ($cnt)' : base,
        key: key,
        acento: acento,
      ));
    }

    agregar('todos', 'Todos', key: const ValueKey('mc_chip_todos'));
    agregar('con_deuda', 'Con deuda', key: const ValueKey('mc_chip_con_deuda'));
    agregar('con_ficha', 'Con ficha', key: const ValueKey('mc_chip_con_ficha'), acento: _teal, condicion: _fichaCreditoDisponible);
    agregar(_filtroAlerta, 'Vencidos +$_diasAlerta d', key: const ValueKey('mc_chip_vencidos'), acento: p.redInk);
    agregar('toca_contactar', 'Toca contactar', key: const ValueKey('mc_chip_contactar'), acento: p.orangeInk);
    agregar('sin_ficha', 'Sin ficha', key: const ValueKey('mc_chip_sin_ficha'), condicion: _fichaCreditoDisponible);
    agregar('falta_expediente', 'Falta fotos', key: const ValueKey('mc_chip_falta_exp'), condicion: _expedienteDisponible);
    return lista;
  }

  Widget _construirFiltros(FcPaleta p) {
    final alcances = _alcancesRapidos(p);
    final nAvanzados = _conteoFiltrosAvanzados;
    final tokens = <({String label, VoidCallback alQuitar})>[];

    final fNoTodos = _filtrosSel.where((e) => e != 'todos').toList();
    if (fNoTodos.length > 1) {
      for (final fk in fNoTodos) {
        tokens.add((
          label: _filtrosCatalogo[fk] ?? fk,
          alQuitar: () {
            setState(() {
              final nuevo = fNoTodos.where((x) => x != fk).toList();
              _filtrosSel = nuevo.isEmpty ? ['todos'] : nuevo;
            });
            _cargarDatos(reiniciar: true);
          },
        ));
      }
    }
    for (final sv in _sinVisitaSel) {
      final et = aTexto(_sinVisitaCatalogo[sv]?['etiqueta']);
      tokens.add((
        label: et.isNotEmpty ? et : sv,
        alQuitar: () {
          setState(() => _sinVisitaSel = _sinVisitaSel.where((x) => x != sv).toList());
          _cargarDatos(reiniciar: true);
        },
      ));
    }
    for (final vid in _vendedoresSel) {
      final vMapa = _vendedores.where((v) => aInt(v['id']) == vid).firstOrNull;
      final nom = vMapa != null ? aTexto(vMapa['nombre']) : 'Vendedor #$vid';
      tokens.add((
        label: 'Vend: $nom',
        alQuitar: () {
          setState(() => _vendedoresSel = _vendedoresSel.where((x) => x != vid).toList());
          _cargarDatos(reiniciar: true);
        },
      ));
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: FcGrupo(
        padding: const EdgeInsets.fromLTRB(11, 10, 11, 9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Barra de búsqueda estilo iOS (42 dp)
            SizedBox(
              height: 42,
              child: TextField(
                key: const ValueKey('mc_buscar'),
                controller: _buscarCtrl,
                style: TextStyle(fontSize: 15, color: p.label),
                decoration: InputDecoration(
                  hintText: 'Buscar cliente, empresa, RIF o teléfono',
                  hintStyle: TextStyle(fontSize: 14.5, color: p.label2),
                  prefixIcon: Icon(Icons.search_rounded, size: 20, color: p.label2),
                  suffixIcon: _buscar.isNotEmpty
                      ? IconButton(
                          tooltip: 'Limpiar búsqueda',
                          icon: Icon(Icons.cancel_rounded, size: 19, color: p.label2),
                          onPressed: () {
                            _buscarCtrl.clear();
                            setState(() => _buscar = '');
                            _cargarDatos(reiniciar: true);
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: p.fill,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                ),
                onChanged: (v) {
                  setState(() => _buscar = v);
                  _debounce?.cancel();
                  _debounce = Timer(const Duration(milliseconds: 320), () => _cargarDatos(reiniciar: true));
                },
              ),
            ),
            const SizedBox(height: 10),
            // Alcances rápidos de 1 toque (Scope Bar)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var i = 0; i < alcances.length; i++) ...[
                    if (i > 0) const SizedBox(width: 7),
                    _chipAlcance(
                      p: p,
                      texto: alcances[i].label,
                      clave: alcances[i].key,
                      activo: alcances[i].id == 'todos'
                          ? (_filtrosSel.isEmpty || (_filtrosSel.length == 1 && _filtrosSel.first == 'todos'))
                          : (_filtrosSel.length == 1 && _filtrosSel.first == alcances[i].id),
                      colorActivo: alcances[i].acento ?? p.tint,
                      onTap: () => _seleccionarAlcanceRapido(alcances[i].id),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 9),
            // Fila práctica: botón unificado Filtros + Orden rápido + Limpiar
            Row(
              children: [
                _botonControlFiltro(
                  p: p,
                  clave: const ValueKey('mc_btn_filtros'),
                  icono: Icons.tune_rounded,
                  texto: nAvanzados > 0 ? 'Filtros ($nAvanzados)' : 'Más filtros',
                  activo: nAvanzados > 0,
                  onTap: _abrirHojaFiltrosUnificada,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _botonControlFiltro(
                    p: p,
                    clave: const ValueKey('mc_btn_orden'),
                    icono: Icons.swap_vert_rounded,
                    texto: _ordenesCatalogo[_orden] ?? 'Ordenar',
                    activo: _orden != 'deuda',
                    alinearIzquierda: true,
                    onTap: _abrirOrden,
                  ),
                ),
                if (_hayFiltrosActivos) ...[
                  const SizedBox(width: 6),
                  TextButton(
                    key: const ValueKey('mc_btn_limpiar'),
                    style: TextButton.styleFrom(
                      foregroundColor: p.tint,
                      minimumSize: const Size(44, 38),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                    ),
                    onPressed: _limpiarTodo,
                    child: const Text('Limpiar', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                  ),
                ],
              ],
            ),
            if (tokens.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final t in tokens)
                    Material(
                      color: p.tintSoft,
                      borderRadius: BorderRadius.circular(999),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(999),
                        onTap: t.alQuitar,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(10, 5, 7, 5),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  t.label,
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.tint),
                                ),
                              ),
                              const SizedBox(width: 4),
                              Icon(Icons.close_rounded, size: 14, color: p.tint),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _chipAlcance({
    required FcPaleta p,
    required String texto,
    required bool activo,
    required Color colorActivo,
    required VoidCallback onTap,
    Key? clave,
  }) {
    return Material(
      key: clave,
      color: activo ? colorActivo : p.fill,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 38),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
            child: Center(
              child: Text(
                texto,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: activo ? FontWeight.w700 : FontWeight.w600,
                  color: activo ? Colors.white : p.label,
                  fontFeatures: fcTabular,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _botonControlFiltro({
    required FcPaleta p,
    required IconData icono,
    required String texto,
    required bool activo,
    required VoidCallback onTap,
    Key? clave,
    bool alinearIzquierda = false,
  }) {
    return Material(
      key: clave,
      color: activo ? p.tintSoft : p.fill,
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        borderRadius: BorderRadius.circular(11),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 38),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
            child: Row(
              mainAxisSize: alinearIzquierda ? MainAxisSize.max : MainAxisSize.min,
              children: [
                Icon(icono, size: 16.5, color: activo ? p.tint : p.label2),
                const SizedBox(width: 6),
                if (alinearIzquierda)
                  Expanded(
                    child: Text(
                      texto,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: activo ? p.tint : p.label,
                      ),
                    ),
                  )
                else
                  Text(
                    texto,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: activo ? p.tint : p.label,
                      fontFeatures: fcTabular,
                    ),
                  ),
                const SizedBox(width: 3),
                Icon(Icons.keyboard_arrow_down_rounded, size: 17, color: activo ? p.tint : p.label2),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _construirAlerta(int venc, FcPaleta p) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: p.redSoft,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: p.red.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(Icons.warning_amber_rounded, size: 20, color: p.redInk),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              venc == 1
                  ? '1 cliente supera $_diasAlerta días vencidos.'
                  : '$venc clientes superan $_diasAlerta días vencidos.',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: p.redInk, fontFeatures: fcTabular),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: () {
              setState(() => _filtrosSel = [_filtroAlerta]);
              _cargarDatos(reiniciar: true);
            },
            style: FilledButton.styleFrom(
              backgroundColor: p.redInk,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 38),
              padding: const EdgeInsets.symmetric(horizontal: 13),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
            ),
            child: const Text('Ver ahora', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  Widget _construirKpis(Map<String, dynamic> r, FcPaleta p) {
    final fact = aNum(r['facturado']);
    final abon = aNum(r['abonado']);
    final falta = aNum(r['falta']);
    final progreso = fact > 0 ? (abon / fact).clamp(0.0, 1.0) : 0.0;
    final pct = fact > 0 ? (abon * 100 / fact).round() : 0;
    final tocan = aInt(_conteos['toca_contactar']);

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: FcGrupo(
        padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 6,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => _seleccionarAlcanceRapido('con_deuda'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                'FALTA POR PAGAR',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.4,
                                  color: p.label2,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            _PastillaSemantica(
                              texto: '$pct%',
                              fondo: pct >= 70 ? p.greenSoft : p.tintSoft,
                              letra: pct >= 70 ? p.greenInk : p.tint,
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            _dinero(falta, _moneda),
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.5,
                              color: falta > 0.01 ? p.redInk : p.greenInk,
                              fontFeatures: fcTabular,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 5,
                  child: Row(
                    children: [
                      Expanded(
                        child: _miniTileCompacto(
                          p: p,
                          titulo: 'CLIENTES',
                          valor: '${aInt(r['clientes'])}',
                          subtitulo: '${aInt(r['facturas'])} fact.',
                          onTap: () => _seleccionarAlcanceRapido('con_deuda'),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _miniTileCompacto(
                          p: p,
                          titulo: 'CONTACTAR',
                          valor: '$tocan',
                          subtitulo: tocan > 0 ? 'hoy' : 'al día',
                          colorValor: tocan > 0 ? p.orangeInk : p.greenInk,
                          onTap: () => _seleccionarAlcanceRapido('toca_contactar'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: progreso,
                minHeight: 5,
                backgroundColor: p.fill,
                valueColor: AlwaysStoppedAnimation<Color>(p.green),
              ),
            ),
            const SizedBox(height: 7),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Facturado: ${_dinero(fact, _moneda)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.label2, fontFeatures: fcTabular),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  'Abonado: ${_dinero(abon, _moneda)}',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.greenInk, fontFeatures: fcTabular),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniTileCompacto({
    required FcPaleta p,
    required String titulo,
    required String valor,
    required String subtitulo,
    required VoidCallback onTap,
    Color? colorValor,
  }) {
    return Material(
      color: p.bg,
      borderRadius: BorderRadius.circular(11),
      child: InkWell(
        borderRadius: BorderRadius.circular(11),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                titulo,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: p.label2),
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  valor,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: colorValor ?? p.label,
                    fontFeatures: fcTabular,
                  ),
                ),
              ),
              Text(
                subtitulo,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: p.label2, fontFeatures: fcTabular),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tarjetaCliente(Map<String, dynamic> c, FcPaleta p) {
    final alerta = aBool(c['hay_que_llamarlo']);
    final deuda = aNum(c['deuda']);
    final diasV = c['dias_vencidos'] == null ? null : aInt(c['dias_vencidos']);
    final diasSV = c['dias_sin_visitar'] == null ? null : aInt(c['dias_sin_visitar']);
    final comp = aTexto(c['compromiso']);
    final tel = aTexto(c['telefono']);
    final vend = aTexto(c['vendedor']);
    final emp = aTexto(c['empresa']);
    final rif = aTexto(c['rif']);

    final muestraFicha = _fichaCreditoDisponible || c.containsKey('ficha_completa') || c.containsKey('ficha_existe');
    final fichaExiste = aBool(c['ficha_existe']);
    final fichaCompleta = aBool(c['ficha_completa']);
    final fichaLlenos = aInt(c['ficha_llenos']);
    final fichaTotal = aInt(c['ficha_total']) > 0 ? aInt(c['ficha_total']) : 9;

    final muestraExp = _expedienteDisponible || c.containsKey('expediente_listos') || c.containsKey('expediente_completo');
    final expListos = aInt(c['expediente_listos']);
    final expTotal = aInt(c['expediente_total']) > 0 ? aInt(c['expediente_total']) : 7;
    final expCompleto = aBool(c['expediente_completo']) || expListos >= expTotal;

    final colorDeuda = deuda <= 0.01
        ? p.greenInk
        : (alerta || (diasV != null && diasV > 0) ? p.redInk : p.orangeInk);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        decoration: BoxDecoration(
          color: p.card,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: alerta ? p.red.withValues(alpha: 0.45) : p.sep,
            width: alerta ? 1.1 : 0.75,
          ),
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => _abrirFicha(aInt(c['id']), aTexto(c['nombre'])),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(15, 13, 13, 13),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              aTexto(c['nombre']),
                              style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, height: 1.25, color: p.label),
                            ),
                            if (emp.isNotEmpty || rif.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  [if (emp.isNotEmpty && emp != aTexto(c['nombre'])) emp, if (rif.isNotEmpty) rif].join(' · '),
                                  style: TextStyle(fontSize: 12.5, color: p.label2, fontFeatures: fcTabular),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _dinero(deuda, _moneda),
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                              color: colorDeuda,
                              fontFeatures: fcTabular,
                            ),
                          ),
                          const SizedBox(width: 3),
                          Icon(Icons.chevron_right_rounded, size: 19, color: p.label3),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 9),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if (diasV != null)
                        _PastillaSemantica(
                          texto: diasV > 0 ? 'Vencido $diasV d' : 'Al día',
                          icono: diasV > 0 ? Icons.schedule_rounded : Icons.check_circle_outline_rounded,
                          fondo: alerta ? p.redSoft : (diasV > 0 ? p.orangeSoft : p.greenSoft),
                          letra: alerta ? p.redInk : (diasV > 0 ? p.orangeInk : p.greenInk),
                        ),
                      if (muestraFicha)
                        _PastillaSemantica(
                          texto: fichaCompleta
                              ? 'Ficha completa'
                              : (fichaExiste ? 'Ficha $fichaLlenos/$fichaTotal' : 'Sin ficha'),
                          fondo: fichaCompleta
                              ? p.greenSoft
                              : (fichaExiste ? p.orangeSoft : p.fill),
                          letra: fichaCompleta ? p.greenInk : (fichaExiste ? p.orangeInk : p.label2),
                        ),
                      if (muestraExp)
                        _PastillaSemantica(
                          texto: expCompleto ? 'Fotos/Exp $expListos/$expTotal' : 'Falta fotos ($expListos/$expTotal)',
                          fondo: expCompleto ? p.greenSoft : p.orangeSoft,
                          letra: expCompleto ? p.greenInk : p.orangeInk,
                        ),
                      _PastillaSemantica(
                        texto: diasSV == null ? 'Nunca visitado' : 'Visita: ${aTexto(c['ultima_visita'])} ($diasSV d)',
                        fondo: diasSV != null && diasSV >= 15 ? p.orangeSoft : p.fill,
                        letra: diasSV != null && diasSV >= 15 ? p.orangeInk : p.label2,
                      ),
                      if (comp.isNotEmpty)
                        _PastillaSemantica(
                          texto: '${aBool(c['toca_contactar']) ? 'Toca ' : 'Próx. '}$comp',
                          fondo: aBool(c['toca_contactar']) ? p.redSoft : p.tintSoft,
                          letra: aBool(c['toca_contactar']) ? p.redInk : p.tint,
                        ),
                    ],
                  ),
                  if (tel.isNotEmpty || vend.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      [if (tel.isNotEmpty) 'Tel: $tel', if (vend.isNotEmpty) 'Vendedor: $vend'].join(' · '),
                      style: TextStyle(fontSize: 12.5, color: p.label2, fontFeatures: fcTabular),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PastillaSeleccionHoja extends StatelessWidget {
  const _PastillaSeleccionHoja({
    required this.texto,
    required this.activa,
    required this.onTap,
    this.icono,
  });

  final String texto;
  final bool activa;
  final VoidCallback onTap;
  final IconData? icono;

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    return Material(
      color: activa ? p.tint : p.fill,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 38),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icono != null) ...[
                  Icon(icono, size: 15, color: activa ? Colors.white : p.label2),
                  const SizedBox(width: 5),
                ],
                Flexible(
                  child: Text(
                    texto,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: activa ? FontWeight.w700 : FontWeight.w600,
                      color: activa ? Colors.white : p.label,
                      fontFeatures: fcTabular,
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
}

/// Pantalla para crear un cliente nuevo en modo **Sin ficha (rápido)** o
/// **Con ficha (crédito + fotos/PDFs opcionales)**.
class NuevoClienteMisClientesPantalla extends StatefulWidget {
  const NuevoClienteMisClientesPantalla({
    super.key,
    required this.api,
    required this.ubicaciones,
    required this.expedienteDisponible,
    required this.fichaCreditoDisponible,
    required this.expedienteDocs,
    required this.expedienteFotos,
    required this.vendedorActualNombre,
    required this.hoy,
    this.elegirArchivo,
  });

  final Api api;
  final List<Map<String, dynamic>> ubicaciones;
  final bool expedienteDisponible;
  final bool fichaCreditoDisponible;
  final Map<String, Map<String, dynamic>> expedienteDocs;
  final Map<String, Map<String, dynamic>> expedienteFotos;
  final String vendedorActualNombre;
  final String hoy;
  final ElegirArchivoMisClientesFn? elegirArchivo;

  @override
  State<NuevoClienteMisClientesPantalla> createState() => _NuevoClienteMisClientesPantallaState();
}

class _NuevoClienteMisClientesPantallaState extends State<NuevoClienteMisClientesPantalla> {
  String _modo = 'sin_ficha';
  String _tipoPersona = 'individual';
  String _prefijoDoc = 'V';
  int? _locationId;

  final _firstNameCtrl = TextEditingController();
  final _lastNameCtrl = TextEditingController();
  final _razonSocialCtrl = TextEditingController();
  final _docNumCtrl = TextEditingController();
  final _mobileCtrl = TextEditingController();
  final _direccionCtrl = TextEditingController();
  final _ciudadCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();

  final _tipoNegocioCtrl = TextEditingController();
  final _puntoRefCtrl = TextEditingController();
  final _tel2Ctrl = TextEditingController();
  final _c1NombreCtrl = TextEditingController();
  final _c1CargoCtrl = TextEditingController();
  final _c2NombreCtrl = TextEditingController();
  final _c2CargoCtrl = TextEditingController();
  final _cotizacionCtrl = TextEditingController();
  final _diasSolCtrl = TextEditingController();
  final _montoSolCtrl = TextEditingController();

  final List<_ReferenciaCtrl> _refs = [];
  final Map<String, ({File archivo, String nombre})> _archivosElegidos = {};

  bool _guardando = false;
  String? _progreso;
  String? _error;

  @override
  void initState() {
    super.initState();
    _refs.add(_ReferenciaCtrl());
    if (widget.ubicaciones.isNotEmpty) {
      _locationId = aInt(widget.ubicaciones.first['id']);
    }
  }

  @override
  void dispose() {
    for (final c in [
      _firstNameCtrl,
      _lastNameCtrl,
      _razonSocialCtrl,
      _docNumCtrl,
      _mobileCtrl,
      _direccionCtrl,
      _ciudadCtrl,
      _emailCtrl,
      _tipoNegocioCtrl,
      _puntoRefCtrl,
      _tel2Ctrl,
      _c1NombreCtrl,
      _c1CargoCtrl,
      _c2NombreCtrl,
      _c2CargoCtrl,
      _cotizacionCtrl,
      _diasSolCtrl,
      _montoSolCtrl,
    ]) {
      c.dispose();
    }
    for (final r in _refs) {
      r.dispose();
    }
    super.dispose();
  }

  Future<void> _elegirArchivoSlot(String slot, {required bool esPdf, required String titulo}) async {
    final ({File archivo, String nombre})? elegido;
    if (widget.elegirArchivo != null) {
      elegido = await widget.elegirArchivo!(slot, esPdf);
    } else if (esPdf) {
      elegido = await _elegirPdfCliente(context);
    } else {
      elegido = await _elegirFotoCliente(context, titulo);
    }
    if (elegido == null || !mounted) return;
    final sel = elegido;
    setState(() => _archivosElegidos[slot] = sel);
  }

  Future<void> _guardar() async {
    if (_guardando) return;
    final esEmp = _tipoPersona == 'business';
    if (!esEmp && (_firstNameCtrl.text.trim().isEmpty || _lastNameCtrl.text.trim().isEmpty)) {
      setState(() => _error = 'Completa el nombre y apellido del cliente.');
      return;
    }
    if (esEmp && _razonSocialCtrl.text.trim().isEmpty) {
      setState(() => _error = 'Completa la razón social de la empresa.');
      return;
    }
    if (_docNumCtrl.text.trim().isEmpty) {
      setState(() => _error = 'Completa el número de cédula o RIF.');
      return;
    }
    if (_mobileCtrl.text.trim().isEmpty) {
      setState(() => _error = 'Completa el teléfono del cliente.');
      return;
    }
    if (_direccionCtrl.text.trim().isEmpty) {
      setState(() => _error = 'Completa la dirección fiscal.');
      return;
    }

    final conFicha = _modo == 'con_ficha';
    if (conFicha) {
      final faltan = <String>[];
      if (_tipoNegocioCtrl.text.trim().isEmpty) faltan.add('Tipo de negocio');
      if (_puntoRefCtrl.text.trim().isEmpty) faltan.add('Punto de referencia');
      if (_c1NombreCtrl.text.trim().isEmpty) faltan.add('Nombre del contacto 1');
      if (_c1CargoCtrl.text.trim().isEmpty) faltan.add('Cargo del contacto 1');
      if (!_refs.any((r) => r.esValida)) faltan.add('Referencia comercial (mín. 1 con marcas y distribuidor)');
      if (faltan.isNotEmpty) {
        setState(() => _error = 'Faltan datos obligatorios de la ficha: ${faltan.join(', ')}.');
        return;
      }
    }

    setState(() {
      _guardando = true;
      _error = null;
      _progreso = 'Creando cliente…';
    });

    final nombreCompleto = esEmp
        ? _razonSocialCtrl.text.trim()
        : '${_firstNameCtrl.text.trim()} ${_lastNameCtrl.text.trim()}'.trim();
    final docCompleto = '$_prefijoDoc-${_docNumCtrl.text.trim()}';

    final payload = <String, dynamic>{
      'modo': _modo,
      'tipo_persona': _tipoPersona,
      'first_name': _firstNameCtrl.text.trim(),
      'last_name': _lastNameCtrl.text.trim(),
      'supplier_business_name': _razonSocialCtrl.text.trim(),
      'tax_prefix': _prefijoDoc,
      'tax_number': _docNumCtrl.text.trim(),
      'mobile': _mobileCtrl.text.trim(),
      'address_line_1': _direccionCtrl.text.trim(),
      'city': _ciudadCtrl.text.trim(),
      'email': _emailCtrl.text.trim(),
      if (_locationId != null && _locationId! > 0) 'location_id': _locationId,
    };

    if (conFicha) {
      payload.addAll({
        'ficha_fecha': widget.hoy,
        'vendedor_nombre': widget.vendedorActualNombre,
        'ficha_razon_social': nombreCompleto,
        'ficha_direccion': _ciudadCtrl.text.trim().isNotEmpty
            ? '${_direccionCtrl.text.trim()}, ${_ciudadCtrl.text.trim()}'
            : _direccionCtrl.text.trim(),
        'ficha_rif': docCompleto,
        'tipo_negocio': _tipoNegocioCtrl.text.trim(),
        'punto_referencia': _puntoRefCtrl.text.trim(),
        'telefono_1': _mobileCtrl.text.trim(),
        'telefono_2': _tel2Ctrl.text.trim(),
        'contacto_1_nombre': _c1NombreCtrl.text.trim(),
        'contacto_1_cargo': _c1CargoCtrl.text.trim(),
        'contacto_2_nombre': _c2NombreCtrl.text.trim(),
        'contacto_2_cargo': _c2CargoCtrl.text.trim(),
        'referencias_comerciales': _refs.where((r) => r.esValida).map((r) => r.toJson()).toList(),
        'numero_cotizacion': _cotizacionCtrl.text.trim(),
        if (_diasSolCtrl.text.trim().isNotEmpty) 'dias_solicitados': int.tryParse(_diasSolCtrl.text.trim()),
        if (_montoSolCtrl.text.trim().isNotEmpty) 'monto_solicitado': double.tryParse(_montoSolCtrl.text.trim().replaceAll(',', '.')),
      });
    }

    try {
      final r = exigirExito(await widget.api.postJson('/mi-panel/mis-clientes/clientes', payload));
      final nuevoId = aInt(aMapa(r['cliente'])['id']);
      final advertencias = <String>[];

      if (conFicha && nuevoId > 0 && _archivosElegidos.isNotEmpty) {
        var i = 0;
        final total = _archivosElegidos.length;
        for (final entry in _archivosElegidos.entries) {
          i++;
          if (mounted) setState(() => _progreso = 'Subiendo archivo $i/$total…');
          try {
            exigirExito(await widget.api.subir(
              '/mi-panel/mis-clientes/$nuevoId/expediente',
              campos: {'slot': entry.key},
              archivo: entry.value.archivo,
              nombre: entry.value.nombre,
              campoArchivo: 'archivo',
            ));
          } on ApiError catch (e) {
            advertencias.add('${entry.key}: ${e.mensaje}');
          }
        }
      }

      if (!mounted) return;
      final baseMsg = aTexto(r['msg']).isNotEmpty ? aTexto(r['msg']) : 'Cliente creado correctamente.';
      avisoCorto(
        context,
        advertencias.isEmpty ? baseMsg : '$baseMsg (Aviso archivos: ${advertencias.join('; ')})',
        mal: advertencias.isNotEmpty,
      );
      Navigator.of(context).pop(true);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _guardando = false;
        _progreso = null;
        _error = e.mensaje;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    final esEmp = _tipoPersona == 'business';
    final conFicha = _modo == 'con_ficha';

    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        title: Text('Nuevo cliente', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: p.label)),
        backgroundColor: p.bg,
        surfaceTintColor: Colors.transparent,
        foregroundColor: p.label,
        bottom: _guardando
            ? PreferredSize(preferredSize: const Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2, color: p.tint))
            : null,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 36),
        children: [
          SegmentedButton<String>(
            segments: [
              const ButtonSegment(
                value: 'sin_ficha',
                icon: Icon(Icons.flash_on_rounded, size: 18),
                label: Text('Sin ficha'),
              ),
              ButtonSegment(
                value: 'con_ficha',
                enabled: widget.fichaCreditoDisponible,
                icon: const Icon(Icons.assignment_turned_in_outlined, size: 18),
                label: const Text('Con ficha'),
              ),
            ],
            selected: {_modo},
            onSelectionChanged: (s) => setState(() {
              _modo = s.first;
              _error = null;
            }),
          ),
          const SizedBox(height: 8),
          Text(
            conFicha
                ? 'Crea el cliente junto con su ficha de crédito y, opcionalmente, sus PDFs y fotos del local.'
                : 'Alta rápida solo con datos básicos. Después puedes completar su ficha y fotos cuando quieras.',
            style: TextStyle(fontSize: 13, color: p.label2),
          ),
          const SizedBox(height: 14),
          _seccion(
            p,
            'Datos básicos',
            [
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'individual', label: Text('Persona natural')),
                  ButtonSegment(value: 'business', label: Text('Empresa')),
                ],
                selected: {_tipoPersona},
                onSelectionChanged: (s) => setState(() {
                  _tipoPersona = s.first;
                  if (_tipoPersona == 'business' && _prefijoDoc == 'V') _prefijoDoc = 'J';
                  if (_tipoPersona == 'individual' && _prefijoDoc == 'J') _prefijoDoc = 'V';
                }),
              ),
              const SizedBox(height: 12),
              if (!esEmp) ...[
                TextField(
                  key: const ValueKey('nc_first_name'),
                  controller: _firstNameCtrl,
                  decoration: const InputDecoration(labelText: 'Nombre *', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey('nc_last_name'),
                  controller: _lastNameCtrl,
                  decoration: const InputDecoration(labelText: 'Apellido *', border: OutlineInputBorder()),
                ),
              ] else
                TextField(
                  key: const ValueKey('nc_razon_social'),
                  controller: _razonSocialCtrl,
                  decoration: const InputDecoration(labelText: 'Razón social / Empresa *', border: OutlineInputBorder()),
                ),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 82,
                    child: DropdownButtonFormField<String>(
                      initialValue: _prefijoDoc,
                      decoration: const InputDecoration(labelText: 'Tipo', border: OutlineInputBorder()),
                      items: _prefijosDoc.map((pf) => DropdownMenuItem(value: pf, child: Text(pf))).toList(),
                      onChanged: (v) {
                        if (v != null) setState(() => _prefijoDoc = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      key: const ValueKey('nc_doc_num'),
                      controller: _docNumCtrl,
                      decoration: const InputDecoration(labelText: 'Cédula / RIF *', border: OutlineInputBorder()),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey('nc_mobile'),
                controller: _mobileCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Teléfono *', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey('nc_direccion'),
                controller: _direccionCtrl,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Dirección fiscal *', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _ciudadCtrl,
                      decoration: const InputDecoration(labelText: 'Ciudad', border: OutlineInputBorder()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _emailCtrl,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(labelText: 'Correo', border: OutlineInputBorder()),
                    ),
                  ),
                ],
              ),
              if (widget.ubicaciones.length > 1) ...[
                const SizedBox(height: 10),
                DropdownButtonFormField<int>(
                  initialValue: _locationId,
                  decoration: const InputDecoration(labelText: 'Tienda / Ubicación', border: OutlineInputBorder()),
                  items: widget.ubicaciones
                      .map((u) => DropdownMenuItem(value: aInt(u['id']), child: Text(aTexto(u['nombre']))))
                      .toList(),
                  onChanged: (v) => setState(() => _locationId = v),
                ),
              ],
            ],
          ),
          if (conFicha) ...[
            const SizedBox(height: 12),
            _seccion(
              p,
              'Ficha de crédito (obligatorios)',
              [
                TextField(
                  key: const ValueKey('nc_tipo_negocio'),
                  controller: _tipoNegocioCtrl,
                  decoration: const InputDecoration(labelText: 'Tipo de negocio *', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey('nc_punto_ref'),
                  controller: _puntoRefCtrl,
                  decoration: const InputDecoration(labelText: 'Punto de referencia *', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _tel2Ctrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(labelText: 'Teléfono 2 (opcional)', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('nc_c1_nombre'),
                        controller: _c1NombreCtrl,
                        decoration: const InputDecoration(labelText: 'Contacto 1 nombre *', border: OutlineInputBorder()),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        key: const ValueKey('nc_c1_cargo'),
                        controller: _c1CargoCtrl,
                        decoration: const InputDecoration(labelText: 'Cargo *', border: OutlineInputBorder()),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _c2NombreCtrl,
                        decoration: const InputDecoration(labelText: 'Contacto 2 (opc.)', border: OutlineInputBorder()),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _c2CargoCtrl,
                        decoration: const InputDecoration(labelText: 'Cargo 2 (opc.)', border: OutlineInputBorder()),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text('Referencias comerciales (mín. 1) *', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: p.label)),
                const SizedBox(height: 8),
                for (var i = 0; i < _refs.length; i++)
                  _filaReferencia(p, _refs[i], i, _refs.length > 1, () {
                    setState(() {
                      _refs.removeAt(i).dispose();
                    });
                  }),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => setState(() => _refs.add(_ReferenciaCtrl())),
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Agregar referencia'),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _cotizacionCtrl,
                        decoration: const InputDecoration(labelText: 'Nro. cotización', border: OutlineInputBorder()),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _diasSolCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Días solic.', border: OutlineInputBorder()),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: _montoSolCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: 'Monto solic.', border: OutlineInputBorder()),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            if (widget.expedienteDisponible) ...[
              const SizedBox(height: 12),
              _seccion(
                p,
                'Documentos PDF y fotos del local (opcional)',
                [
                  Text('Documentos (PDF)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.label2)),
                  const SizedBox(height: 6),
                  for (final e in widget.expedienteDocs.entries) _slotSelector(p, e.key, e.value, esPdf: true),
                  const SizedBox(height: 10),
                  Text('Fotos del local', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.label2)),
                  const SizedBox(height: 6),
                  for (final e in widget.expedienteFotos.entries) _slotSelector(p, e.key, e.value, esPdf: false),
                ],
              ),
            ],
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: p.redSoft,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.red.withValues(alpha: 0.35)),
              ),
              child: Text(_error!, style: TextStyle(color: p.redInk, fontWeight: FontWeight.w700)),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton.icon(
            key: const ValueKey('nc_btn_guardar'),
            style: FilledButton.styleFrom(
              backgroundColor: p.tint,
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            onPressed: _guardando ? null : _guardar,
            icon: Icon(conFicha ? Icons.assignment_turned_in_rounded : Icons.person_add_rounded),
            label: Text(
              _guardando ? (_progreso ?? 'Guardando…') : (conFicha ? 'Crear cliente con ficha' : 'Crear cliente'),
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
            ),
          ),
        ],
      ),
    );
  }

  Widget _slotSelector(FcPaleta p, String slot, Map<String, dynamic> meta, {required bool esPdf}) {
    final titulo = aTexto(meta['titulo']).isNotEmpty ? aTexto(meta['titulo']) : slot;
    final elegido = _archivosElegidos[slot];
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: p.bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: elegido != null ? p.green : p.sep),
      ),
      child: Row(
        children: [
          Icon(esPdf ? Icons.picture_as_pdf_rounded : Icons.photo_camera_outlined, color: elegido != null ? p.greenInk : p.label2, size: 20),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(titulo, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: p.label)),
                Text(
                  elegido != null ? elegido.nombre : aTexto(meta['ayuda']),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: elegido != null ? p.greenInk : p.label2),
                ),
              ],
            ),
          ),
          if (elegido != null)
            IconButton(
              tooltip: 'Quitar',
              icon: Icon(Icons.close_rounded, size: 18, color: p.redInk),
              onPressed: _guardando ? null : () => setState(() => _archivosElegidos.remove(slot)),
            ),
          TextButton(
            key: ValueKey('nc_pick_$slot'),
            onPressed: _guardando ? null : () => _elegirArchivoSlot(slot, esPdf: esPdf, titulo: titulo),
            child: Text(elegido != null ? 'Cambiar' : (esPdf ? 'PDF' : 'Foto')),
          ),
        ],
      ),
    );
  }

  Widget _seccion(FcPaleta p, String titulo, List<Widget> hijos) => FcGrupo(
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(titulo, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: p.label)),
            const SizedBox(height: 12),
            ...hijos,
          ],
        ),
      );

  Widget _filaReferencia(FcPaleta p, _ReferenciaCtrl r, int idx, bool puedeBorrar, VoidCallback alBorrar) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: p.bg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: p.sep),
        ),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(child: Text('Referencia #${idx + 1}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.label2))),
                if (puedeBorrar)
                  IconButton(
                    tooltip: 'Quitar referencia',
                    icon: Icon(Icons.delete_outline_rounded, size: 18, color: p.redInk),
                    onPressed: alBorrar,
                  ),
              ],
            ),
            TextField(
              key: ValueKey('nc_ref_marcas_$idx'),
              controller: r.marcas,
              decoration: const InputDecoration(labelText: 'Marcas *', isDense: true, border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            TextField(
              key: ValueKey('nc_ref_dist_$idx'),
              controller: r.distribuidor,
              decoration: const InputDecoration(labelText: 'Distribuidor / Proveedor *', isDense: true, border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: r.telefono,
                    decoration: const InputDecoration(labelText: 'Teléfono', isDense: true, border: OutlineInputBorder()),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: TextField(
                    controller: r.diasCredito,
                    decoration: const InputDecoration(labelText: 'Días créd.', isDense: true, border: OutlineInputBorder()),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: TextField(
                    controller: r.promedioCompra,
                    decoration: const InputDecoration(labelText: 'Prom. compra', isDense: true, border: OutlineInputBorder()),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
}

/// Ficha completa del cliente dentro de «Mis Clientes».
/// Incluye las 6 pestañas: Resumen, Ficha crédito (mismo componente Apple HIG que la herramienta),
/// Fotos / Exp, Facturas (con detalle de productos con foto, descuento/descuento perdido y salto a
/// la ficha de cada cobro), Visitas y Gestiones / Histórico. Teléfono en texto plano seleccionable
/// (SIN botones de Llamar ni WhatsApp).
class FichaMisClientesPantalla extends StatefulWidget {
  const FichaMisClientesPantalla({
    super.key,
    required this.api,
    required this.clienteId,
    required this.nombreInicial,
    required this.moneda,
    required this.motivos,
    required this.motivoAnalisisNombre,
    required this.resultados,
    required this.hoy,
    this.exportarArchivo,
    this.elegirArchivo,
    this.alExportarPdfFicha,
  });

  final Api api;
  final int clienteId;
  final String nombreInicial;
  final String moneda;
  final Map<String, String> motivos;
  final String motivoAnalisisNombre;
  final Map<String, String> resultados;
  final String hoy;
  final ExportarMisClientesFn? exportarArchivo;
  final ElegirArchivoMisClientesFn? elegirArchivo;
  final ExportarPdfFichaCreditoFn? alExportarPdfFicha;

  @override
  State<FichaMisClientesPantalla> createState() => _FichaMisClientesPantallaState();
}

class _FichaMisClientesPantallaState extends State<FichaMisClientesPantalla> {
  Map<String, dynamic>? _ficha;
  String? _error;
  bool _cargando = true;
  bool _bajandoEstadoCuenta = false;
  String _facFiltro = 'todas';

  // Expediente / Fotos
  final Set<String> _expOcupados = {};

  // Histórico
  List<Map<String, dynamic>> _histEventos = [];
  int _histPagina = 1;
  bool _histHayMas = false;
  bool _histCargado = false;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/mis-clientes/${widget.clienteId}/ficha'));
      if (!mounted) return;
      setState(() {
        _ficha = r;
        _cargando = false;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _error = e.mensaje;
      });
    }
  }

  Future<void> _exportarEstadoCuentaPdf(String nombreCliente) async {
    if (_bajandoEstadoCuenta) return;
    setState(() => _bajandoEstadoCuenta = true);
    final limpio = nombreCliente.trim().isEmpty ? 'cliente_${widget.clienteId}' : nombreCliente.trim().replaceAll(RegExp(r'[\\/:*?"<>|]+'), ' ');
    await _descargarYAbrir(
      context,
      widget.api,
      Uri.parse('$apiBase/mi-panel/mis-clientes/${widget.clienteId}/estado-cuenta'),
      'Estado de cuenta - $limpio.pdf',
      excel: false,
      custom: widget.exportarArchivo,
    );
    if (mounted) setState(() => _bajandoEstadoCuenta = false);
  }

  Future<void> _abrirDetalleFactura(Map<String, dynamic> f, String nombreCliente) async {
    final txId = aInt(f['id']) > 0 ? aInt(f['id']) : aInt(f['tx']);
    if (txId <= 0) return;
    final numTxt = aTexto(f['numero']).isNotEmpty ? aTexto(f['numero']) : aTexto(f['invoice_no']);
    await verDocumentoMisClientes(
      context,
      widget.api,
      clienteId: widget.clienteId,
      transaccionId: txId,
      numeroInicial: numTxt,
      nombreCliente: nombreCliente,
      moneda: widget.moneda,
      exportarArchivo: widget.exportarArchivo,
    );
  }

  Future<void> _subirSlotExpediente(String slot, {required bool esPdf, required String titulo}) async {
    if (_expOcupados.contains(slot)) return;
    final ({File archivo, String nombre})? elegido;
    if (widget.elegirArchivo != null) {
      elegido = await widget.elegirArchivo!(slot, esPdf);
    } else if (esPdf) {
      elegido = await _elegirPdfCliente(context);
    } else {
      elegido = await _elegirFotoCliente(context, titulo);
    }
    if (elegido == null || !mounted) return;
    setState(() => _expOcupados.add(slot));
    try {
      final res = exigirExito(await widget.api.subir(
        '/mi-panel/mis-clientes/${widget.clienteId}/expediente',
        campos: {'slot': slot},
        archivo: elegido.archivo,
        nombre: elegido.nombre,
        campoArchivo: 'archivo',
      ));
      if (!mounted) return;
      if (res['estado'] is Map && _ficha != null) {
        final expActual = aMapa(_ficha!['expediente']);
        setState(() {
          _ficha = {
            ..._ficha!,
            'expediente': {...expActual, 'estado': aMapa(res['estado'])},
          };
        });
      }
      avisoCorto(context, aTexto(res['msg']).isNotEmpty ? aTexto(res['msg']) : 'Archivo guardado.');
    } on ApiError catch (e) {
      if (mounted) avisoCorto(context, e.sinRed ? 'Sin conexión: no se pudo subir el archivo.' : e.mensaje, mal: true);
    } finally {
      if (mounted) setState(() => _expOcupados.remove(slot));
    }
  }

  Future<void> _eliminarSlotExpediente(String slot, String titulo) async {
    if (_expOcupados.contains(slot)) return;
    final p = FcPaleta.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Quitar archivo'),
        content: Text('¿Quitar «$titulo» del expediente de este cliente?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: p.redInk),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Quitar'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _expOcupados.add(slot));
    try {
      final res = exigirExito(await widget.api.post('/mi-panel/mis-clientes/${widget.clienteId}/expediente/$slot/eliminar'));
      if (!mounted) return;
      if (res['estado'] is Map && _ficha != null) {
        final expActual = aMapa(_ficha!['expediente']);
        setState(() {
          _ficha = {
            ..._ficha!,
            'expediente': {...expActual, 'estado': aMapa(res['estado'])},
          };
        });
      }
      avisoCorto(context, aTexto(res['msg']).isNotEmpty ? aTexto(res['msg']) : 'Archivo quitado.');
    } on ApiError catch (e) {
      if (mounted) avisoCorto(context, e.sinRed ? 'Sin conexión: no se pudo quitar el archivo.' : e.mensaje, mal: true);
    } finally {
      if (mounted) setState(() => _expOcupados.remove(slot));
    }
  }

  Future<void> _cargarHistorico({bool mas = false}) async {
    if (!mas) {
      _histPagina = 1;
      _histEventos = [];
    }
    try {
      final r = exigirExito(await widget.api.get(
        '/mi-panel/mis-clientes/${widget.clienteId}/historico',
        query: {'pagina': '$_histPagina'},
      ));
      if (!mounted) return;
      final nuevos = aListaDeMapas(r['eventos']);
      setState(() {
        _histCargado = true;
        _histEventos = mas ? [..._histEventos, ...nuevos] : nuevos;
        _histHayMas = aBool(r['hay_mas']);
      });
    } catch (_) {
      if (mounted) setState(() => _histCargado = true);
    }
  }

  Future<void> _abrirFormGestion() async {
    final p = FcPaleta.of(context);
    final motivoCtrl = ValueNotifier<String>(widget.motivos.keys.isNotEmpty ? widget.motivos.keys.first : 'cobro');
    final resCtrl = ValueNotifier<String>(widget.resultados.keys.isNotEmpty ? widget.resultados.keys.first : 'contesto');
    final compCtrl = TextEditingController();
    final obsCtrl = TextEditingController();
    String? err;
    var guardando = false;

    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: p.card,
      builder: (hoja) => StatefulBuilder(
        builder: (ctx, setH) => Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.viewInsetsOf(hoja).bottom + 16),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Registrar gestión', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: p.label)),
                const SizedBox(height: 12),
                ValueListenableBuilder<String>(
                  valueListenable: motivoCtrl,
                  builder: (_, val, __) => DropdownButtonFormField<String>(
                    initialValue: val,
                    decoration: const InputDecoration(labelText: 'Motivo *', border: OutlineInputBorder()),
                    items: widget.motivos.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value))).toList(),
                    onChanged: (v) {
                      if (v != null) motivoCtrl.value = v;
                    },
                  ),
                ),
                const SizedBox(height: 10),
                ValueListenableBuilder<String>(
                  valueListenable: resCtrl,
                  builder: (_, val, __) => DropdownButtonFormField<String>(
                    initialValue: val,
                    decoration: const InputDecoration(labelText: '¿Cómo salió? *', border: OutlineInputBorder()),
                    items: widget.resultados.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value))).toList(),
                    onChanged: (v) {
                      if (v != null) resCtrl.value = v;
                    },
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: compCtrl,
                  decoration: const InputDecoration(labelText: 'Próximo contacto (YYYY-MM-DD, opcional)', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: obsCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'Observación *', border: OutlineInputBorder()),
                ),
                if (err != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(err!, style: TextStyle(color: p.redInk, fontWeight: FontWeight.w700)),
                  ),
                const SizedBox(height: 12),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: p.tint,
                    minimumSize: const Size.fromHeight(46),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                  ),
                  onPressed: guardando
                      ? null
                      : () async {
                          setH(() {
                            guardando = true;
                            err = null;
                          });
                          try {
                            await widget.api.postJson('/mi-panel/mis-clientes/${widget.clienteId}/gestion', {
                              'motivo': motivoCtrl.value,
                              'resultado': resCtrl.value,
                              'compromiso': compCtrl.text.trim(),
                              'observacion': obsCtrl.text.trim(),
                            });
                            if (hoja.mounted) Navigator.of(hoja).pop(true);
                          } on ApiError catch (e) {
                            setH(() {
                              guardando = false;
                              err = e.mensaje;
                            });
                          }
                        },
                  child: Text(guardando ? 'Guardando…' : 'Guardar gestión', style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    motivoCtrl.dispose();
    resCtrl.dispose();
    compCtrl.dispose();
    obsCtrl.dispose();
    if (ok == true && mounted) {
      avisoCorto(context, 'Gestión registrada.');
      _cargar();
    }
  }

  Future<void> _abrirFormAnalisis() async {
    final p = FcPaleta.of(context);
    var visita = false;
    var proximo = false;
    final fechaVisCtrl = TextEditingController();
    final fechaProxCtrl = TextEditingController();
    final obsVCtrl = TextEditingController();
    final obsDCtrl = TextEditingController();
    String? err;
    var guardando = false;

    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: p.card,
      builder: (hoja) => StatefulBuilder(
        builder: (ctx, setH) => Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.viewInsetsOf(hoja).bottom + 16),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(widget.motivoAnalisisNombre, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: p.label)),
                SwitchListTile(
                  value: visita,
                  title: const Text('¿Visita con la gerencia?'),
                  onChanged: (v) => setH(() => visita = v),
                ),
                if (visita)
                  TextField(
                    controller: fechaVisCtrl,
                    decoration: const InputDecoration(labelText: 'Fecha última visita (YYYY-MM-DD)', border: OutlineInputBorder()),
                  ),
                SwitchListTile(
                  value: proximo,
                  title: const Text('¿Tendrá próximo contacto?'),
                  onChanged: (v) => setH(() => proximo = v),
                ),
                if (proximo)
                  TextField(
                    controller: fechaProxCtrl,
                    decoration: const InputDecoration(labelText: 'Fecha próximo contacto (YYYY-MM-DD) *', border: OutlineInputBorder()),
                  ),
                const SizedBox(height: 8),
                TextField(
                  controller: obsVCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Observación del vendedor', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: obsDCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Observación de la dirección', border: OutlineInputBorder()),
                ),
                if (err != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(err!, style: TextStyle(color: p.redInk, fontWeight: FontWeight.w700)),
                  ),
                const SizedBox(height: 12),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: _morado,
                    minimumSize: const Size.fromHeight(46),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                  ),
                  onPressed: guardando
                      ? null
                      : () async {
                          setH(() {
                            guardando = true;
                            err = null;
                          });
                          try {
                            await widget.api.postJson('/mi-panel/mis-clientes/${widget.clienteId}/analisis', {
                              'visita_gerencia': visita ? '1' : '0',
                              'visita_gerencia_fecha': fechaVisCtrl.text.trim(),
                              'proximo_contacto': proximo ? '1' : '0',
                              'compromiso': fechaProxCtrl.text.trim(),
                              'obs_vendedor': obsVCtrl.text.trim(),
                              'obs_direccion': obsDCtrl.text.trim(),
                            });
                            if (hoja.mounted) Navigator.of(hoja).pop(true);
                          } on ApiError catch (e) {
                            setH(() {
                              guardando = false;
                              err = e.mensaje;
                            });
                          }
                        },
                  child: Text(guardando ? 'Guardando…' : 'Guardar análisis', style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    fechaVisCtrl.dispose();
    fechaProxCtrl.dispose();
    obsVCtrl.dispose();
    obsDCtrl.dispose();
    if (ok == true && mounted) {
      avisoCorto(context, 'Análisis de CxC registrado.');
      _cargar();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    final c = aMapa(_ficha?['cliente']);
    final titulo = aTexto(c['nombre']).isNotEmpty ? aTexto(c['nombre']) : widget.nombreInicial;

    final fcEst = aMapa(aMapa(_ficha?['ficha_credito'])['estado']);
    final fcLlenos = aInt(fcEst['llenos']);
    final fcTotal = aInt(fcEst['total']) > 0 ? aInt(fcEst['total']) : 9;

    final expEst = aMapa(aMapa(_ficha?['expediente'])['estado']);
    final expListos = aInt(expEst['obligatorios_listos']);
    final expTotal = aInt(expEst['obligatorios_total']) > 0 ? aInt(expEst['obligatorios_total']) : 7;

    return DefaultTabController(
      length: 6,
      child: Builder(
        builder: (tabContext) => Scaffold(
          backgroundColor: p.bg,
          appBar: AppBar(
            title: Text(
              titulo,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: p.label),
            ),
            backgroundColor: p.bg,
            surfaceTintColor: Colors.transparent,
            foregroundColor: p.label,
            bottom: TabBar(
              isScrollable: true,
              labelColor: p.tint,
              unselectedLabelColor: p.label2,
              indicatorColor: p.tint,
              dividerColor: p.sep,
              labelStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
              unselectedLabelStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
              onTap: (idx) {
                if (idx == 5 && !_histCargado && _ficha != null) _cargarHistorico();
              },
              tabs: [
                const Tab(text: 'Resumen'),
                Tab(text: _ficha == null ? 'Ficha crédito' : 'Ficha crédito ($fcLlenos/$fcTotal)'),
                Tab(text: _ficha == null ? 'Fotos / Exp' : 'Fotos / Exp ($expListos/$expTotal)'),
                const Tab(text: 'Facturas'),
                const Tab(text: 'Visitas'),
                const Tab(text: 'Gestiones / Histórico'),
              ],
            ),
          ),
          body: _cargando
              ? const CargandoFicha()
              : _error != null || _ficha == null
                  ? CargandoFicha(error: _error ?? 'No disponible', alReintentar: _cargar)
                  : TabBarView(
                      children: [
                        _tabResumen(_ficha!, tabContext, p),
                        _tabFichaCredito(_ficha!, p),
                        _tabExpediente(_ficha!, p),
                        _tabFacturas(_ficha!, p),
                        _tabVisitas(_ficha!, p),
                        _tabGestiones(_ficha!, p),
                      ],
                    ),
        ),
      ),
    );
  }

  Widget _tabResumen(Map<String, dynamic> d, BuildContext tabContext, FcPaleta p) {
    final c = aMapa(d['cliente']);
    final nombreCliente = aTexto(c['nombre']).isNotEmpty ? aTexto(c['nombre']) : widget.nombreInicial;
    final deuda = aNum(d['deuda']);
    final sinProc = aMapa(d['sin_procesar']);
    final uv = d['ultima_visita'] is Map ? aMapa(d['ultima_visita']) : null;
    final tel = aTexto(c['telefono']);
    final facturasPend = aListaDeMapas(d['facturas']);

    final fc = aMapa(d['ficha_credito']);
    final fcDisp = aBool(fc['disponible']);
    final fcEst = aMapa(fc['estado']);
    final fcComp = aBool(fcEst['completa']);
    final fcExiste = aBool(fcEst['existe']);
    final fcLlenos = aInt(fcEst['llenos']);
    final fcTotal = aInt(fcEst['total']) > 0 ? aInt(fcEst['total']) : 9;

    final exp = aMapa(d['expediente']);
    final expDisp = aBool(exp['disponible']);
    final expEst = aMapa(exp['estado']);
    final expListos = aInt(expEst['obligatorios_listos']);
    final expTotal = aInt(expEst['obligatorios_total']) > 0 ? aInt(expEst['obligatorios_total']) : 7;
    final expComp = aBool(expEst['completo']) || expListos >= expTotal;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
      children: [
        // Tarjeta heroica de Deuda Pendiente + Estado de Cuenta PDF
        FcGrupo(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'DEUDA PENDIENTE',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.4, color: p.label2),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _dinero(deuda, widget.moneda),
                          style: TextStyle(
                            fontSize: 25,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.5,
                            color: deuda > 0.01 ? p.redInk : p.greenInk,
                            fontFeatures: fcTabular,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (d['dias_vencidos'] != null)
                    _PastillaSemantica(
                      texto: aInt(d['dias_vencidos']) > 0 ? '${aInt(d['dias_vencidos'])} d vencidos' : 'Al día',
                      fondo: aBool(d['hay_que_llamarlo'])
                          ? p.redSoft
                          : (aInt(d['dias_vencidos']) > 0 ? p.orangeSoft : p.greenSoft),
                      letra: aBool(d['hay_que_llamarlo'])
                          ? p.redInk
                          : (aInt(d['dias_vencidos']) > 0 ? p.orangeInk : p.greenInk),
                    ),
                ],
              ),
              const SizedBox(height: 11),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey('mc_resumen_estado_cuenta'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 42),
                        foregroundColor: p.tint,
                        side: BorderSide(color: p.sep),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                      ),
                      onPressed: _bajandoEstadoCuenta ? null : () => _exportarEstadoCuentaPdf(nombreCliente),
                      icon: const Icon(Icons.picture_as_pdf_outlined, size: 17),
                      label: Text(
                        _bajandoEstadoCuenta ? 'Exportando…' : 'Estado de cuenta',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 42),
                        backgroundColor: p.tintSoft,
                        foregroundColor: p.tint,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                      ),
                      onPressed: () => DefaultTabController.of(tabContext).animateTo(3),
                      icon: const Icon(Icons.receipt_long_rounded, size: 17),
                      label: Text(
                        'Facturas (${facturasPend.length})',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, fontFeatures: fcTabular),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (aInt(sinProc['cantidad']) > 0) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: p.orangeSoft,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.orange.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                Icon(Icons.schedule_rounded, size: 19, color: p.orangeInk),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Cobros sin procesar: ${aInt(sinProc['cantidad'])} por ${_dinero(sinProc['total'], widget.moneda)}. Aún no descuentan la deuda.',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.orangeInk, fontFeatures: fcTabular),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (fcDisp || expDisp) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (fcDisp)
                fcComp
                    ? OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 42)),
                        onPressed: () => DefaultTabController.of(tabContext).animateTo(1),
                        icon: Icon(Icons.assignment_turned_in_rounded, size: 17, color: p.greenInk),
                        label: Text('Ficha completa ($fcLlenos/$fcTotal)'),
                      )
                    : FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: p.tint,
                          minimumSize: const Size(0, 42),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                        ),
                        onPressed: () => DefaultTabController.of(tabContext).animateTo(1),
                        icon: const Icon(Icons.edit_note_rounded, size: 18),
                        label: Text(fcExiste ? 'Completar ficha ($fcLlenos/$fcTotal)' : 'Llenar ficha de crédito'),
                      ),
              if (expDisp)
                expComp
                    ? OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 42)),
                        onPressed: () => DefaultTabController.of(tabContext).animateTo(2),
                        icon: Icon(Icons.photo_library_outlined, size: 17, color: p.greenInk),
                        label: Text('Fotos / Exp ($expListos/$expTotal)'),
                      )
                    : FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: p.orangeInk,
                          minimumSize: const Size(0, 42),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                        ),
                        onPressed: () => DefaultTabController.of(tabContext).animateTo(2),
                        icon: const Icon(Icons.add_a_photo_rounded, size: 17),
                        label: Text('Subir fotos/PDF ($expListos/$expTotal)'),
                      ),
            ],
          ),
        ],
        const SizedBox(height: 14),
        FcGrupo(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (aTexto(c['empresa']).isNotEmpty) _dato(p, 'Empresa', aTexto(c['empresa'])),
              if (aTexto(c['rif']).isNotEmpty) _dato(p, 'RIF / Cédula', aTexto(c['rif'])),
              // Teléfono únicamente como texto plano seleccionable (sin Llamar ni WhatsApp)
              if (tel.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 102,
                        child: Text('Teléfono', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: p.label2)),
                      ),
                      Expanded(
                        child: SelectableText(
                          tel,
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: p.label, fontFeatures: fcTabular),
                        ),
                      ),
                    ],
                  ),
                ),
              if (aTexto(c['correo']).isNotEmpty) _dato(p, 'Correo', aTexto(c['correo'])),
              if (aTexto(c['direccion']).isNotEmpty) _dato(p, 'Dirección', aTexto(c['direccion'])),
              _dato(p, 'Vendedor', aTexto(c['vendedor']).isNotEmpty ? aTexto(c['vendedor']) : 'Sin vendedor'),
              if (fcDisp)
                _dato(
                  p,
                  'Ficha créd.',
                  fcComp ? 'Completa ($fcLlenos/$fcTotal)' : (fcExiste ? 'Incompleta ($fcLlenos/$fcTotal)' : 'Sin ficha'),
                ),
              if (expDisp)
                _dato(
                  p,
                  'Fotos / Exp',
                  expComp ? 'Completo ($expListos/$expTotal)' : 'Faltan archivos ($expListos/$expTotal)',
                ),
              _dato(
                p,
                'Última visita',
                uv == null
                    ? 'Nunca visitado'
                    : '${aTexto(uv['fecha'])} · ${aTexto(uv['tipo'])}${uv['porcentaje'] != null ? ' (${aInt(uv['porcentaje'])}%)' : ''}',
                ultimo: true,
              ),
            ],
          ),
        ),
        if (facturasPend.isNotEmpty) ...[
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Text(
                  'POR COBRAR (${facturasPend.length})',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.45, color: p.label2, fontFeatures: fcTabular),
                ),
              ),
              TextButton(
                onPressed: () => DefaultTabController.of(tabContext).animateTo(3),
                child: Text('Ver todas', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: p.tint)),
              ),
            ],
          ),
          for (final f in facturasPend.take(4)) _tarjetaFacturaInteractiva(f, p, nombreCliente),
        ],
      ],
    );
  }

  /// Pestaña «Ficha crédito»: usa exactamente el mismo `FichaCreditoClienteTab`
  /// Apple HIG con exportación PDF A4, aprobación de Dirección y 5 secciones agrupadas
  /// que la herramienta de Mis clientes.
  Widget _tabFichaCredito(Map<String, dynamic> d, FcPaleta p) {
    final fc = aMapa(d['ficha_credito']);
    final disponible = fc.containsKey('disponible') ? aBool(fc['disponible']) : true;
    if (!disponible) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('La ficha de crédito aún no está disponible.', style: TextStyle(color: p.label2)),
        ),
      );
    }

    final cli = aMapa(d['cliente']);
    final datosBase = aMapa(fc['datos']);
    final datosCompletados = <String, dynamic>{
      if (aTexto(datosBase['fecha']).isEmpty && widget.hoy.isNotEmpty) 'fecha': widget.hoy,
      if (aTexto(datosBase['vendedor_nombre']).isEmpty && aTexto(cli['vendedor']).isNotEmpty)
        'vendedor_nombre': aTexto(cli['vendedor']),
      if (aTexto(datosBase['razon_social']).isEmpty)
        'razon_social': aTexto(cli['empresa']).isNotEmpty ? aTexto(cli['empresa']) : aTexto(cli['nombre']),
      if (aTexto(datosBase['direccion']).isEmpty && aTexto(cli['direccion']).isNotEmpty)
        'direccion': aTexto(cli['direccion']),
      if (aTexto(datosBase['rif']).isEmpty && aTexto(cli['rif']).isNotEmpty) 'rif': aTexto(cli['rif']),
      if (aTexto(datosBase['telefono_1']).isEmpty && aTexto(cli['telefono']).isNotEmpty)
        'telefono_1': aTexto(cli['telefono']),
      ...datosBase,
    };

    final puedeLlenar = fc.containsKey('puede_llenar') ? aBool(fc['puede_llenar']) : true;
    final datosFichaNormalizados = <String, dynamic>{
      'cliente': cli,
      'deuda': d['deuda'],
      'ficha_disponible': disponible,
      'ficha_puede_llenar': puedeLlenar,
      'ficha_estado': aMapa(fc['estado']),
      'ficha_credito': datosCompletados,
      'ficha_credito_aprobado': fc['credito_aprobado'],
      'ficha_imprimir_url': fc['imprimir_url'],
    };

    return FichaCreditoClienteTab(
      api: widget.api,
      clienteId: widget.clienteId,
      datosFicha: datosFichaNormalizados,
      rutaGuardar: '/mi-panel/mis-clientes/${widget.clienteId}/ficha-credito',
      alExportarPdf: widget.alExportarPdfFicha,
      alActualizar: ({required estado, required ficha, credito}) {
        if (!mounted || _ficha == null) return;
        final fcActual = aMapa(_ficha!['ficha_credito']);
        setState(() {
          _ficha = {
            ..._ficha!,
            'ficha_credito': {
              ...fcActual,
              'estado': estado,
              'datos': ficha,
              if (credito != null) 'credito_aprobado': credito,
            },
          };
        });
      },
    );
  }

  Widget _tabExpediente(Map<String, dynamic> d, FcPaleta p) {
    final exp = aMapa(d['expediente']);
    final disponible = exp.containsKey('disponible') ? aBool(exp['disponible']) : true;
    if (!disponible) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('El expediente de fotos y documentos aún no está disponible.', style: TextStyle(color: p.label2)),
        ),
      );
    }

    final est = aMapa(exp['estado']);
    final archivos = aMapa(est['archivos']);
    final docsSlots = _normalizarSlots(exp['documentos'], _docsDefecto);
    final fotosSlots = _normalizarSlots(exp['fotos'], _fotosDefecto);
    final total = aInt(est['obligatorios_total']) > 0 ? aInt(est['obligatorios_total']) : 7;
    final listos = aInt(est['obligatorios_listos']);
    final completo = aBool(est['completo']) || listos >= total;
    final faltan = [
      for (final x in (est['faltan'] is List ? est['faltan'] as List : const []))
        if (aTexto(x).isNotEmpty) aTexto(x),
    ];

    final Color bg;
    final Color fg;
    final String msg;
    if (completo) {
      bg = p.greenSoft;
      fg = p.greenInk;
      msg = 'Expediente completo ($listos/$total): Cédula, RIF y las 5 fotos del local cargados.';
    } else if (listos == 0) {
      bg = p.redSoft;
      fg = p.redInk;
      msg = 'Sin documentos ni fotos cargados (0/$total). Sube Cédula, RIF (PDF) y las 5 fotos del local.';
    } else {
      bg = p.orangeSoft;
      fg = p.orangeInk;
      msg = 'Expediente incompleto ($listos/$total). Faltan: ${faltan.join(', ')}.';
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
      children: [
        Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: fg.withValues(alpha: 0.3)),
          ),
          child: Text(msg, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: fg)),
        ),
        const SizedBox(height: 16),
        Text('1. DOCUMENTOS DEL CLIENTE (PDF)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.4, color: p.label2)),
        const SizedBox(height: 8),
        for (final e in docsSlots.entries)
          _tarjetaSlotExpediente(
            p,
            e.key,
            e.value,
            archivos[e.key] is Map ? aMapa(archivos[e.key]) : null,
            esPdf: true,
          ),
        const SizedBox(height: 14),
        Text('2. FOTOS DE REFERENCIA DEL LOCAL (5 OBLIGATORIAS)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.4, color: p.label2)),
        const SizedBox(height: 8),
        for (final e in fotosSlots.entries)
          _tarjetaSlotExpediente(
            p,
            e.key,
            e.value,
            archivos[e.key] is Map ? aMapa(archivos[e.key]) : null,
            esPdf: false,
          ),
      ],
    );
  }

  Widget _tarjetaSlotExpediente(
    FcPaleta p,
    String slot,
    Map<String, dynamic> meta,
    Map<String, dynamic>? archivo, {
    required bool esPdf,
  }) {
    final titulo = aTexto(meta['titulo']).isNotEmpty ? aTexto(meta['titulo']) : slot;
    final ayuda = aTexto(meta['ayuda']);
    final obligatorio = aBool(meta['obligatorio']);
    final ocupado = _expOcupados.contains(slot);
    final url = aTexto(archivo?['url']);
    final info = [
      aTexto(archivo?['nombre_original']),
      aTexto(archivo?['tamano']),
      aTexto(archivo?['cuando']),
      aTexto(archivo?['quien']),
    ].where((x) => x.isNotEmpty).join(' · ');

    return Container(
      key: ValueKey('mc_exp_slot_$slot'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: archivo != null ? p.green.withValues(alpha: 0.5) : (obligatorio ? p.orange.withValues(alpha: 0.45) : p.sep),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(titulo, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: p.label)),
                    if (ayuda.isNotEmpty) Text(ayuda, style: TextStyle(fontSize: 12.5, color: p.label2)),
                  ],
                ),
              ),
              _PastillaSemantica(
                texto: archivo != null ? 'Listo' : (obligatorio ? 'Falta' : 'Opcional'),
                fondo: archivo != null ? p.greenSoft : (obligatorio ? p.orangeSoft : p.fill),
                letra: archivo != null ? p.greenInk : (obligatorio ? p.orangeInk : p.label2),
              ),
            ],
          ),
          if (!esPdf && url.isNotEmpty) ...[
            const SizedBox(height: 10),
            GestureDetector(
              onTap: () => verImagenes(context, [NetworkImage(url)], titulo: titulo),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(11),
                child: Image.network(
                  url,
                  height: 132,
                  width: double.infinity,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Container(
                    height: 76,
                    color: p.fill,
                    alignment: Alignment.center,
                    child: Text('Vista previa no disponible', style: TextStyle(fontSize: 12.5, color: p.label2)),
                  ),
                ),
              ),
            ),
          ],
          if (info.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(info, style: TextStyle(fontSize: 12, color: p.label2)),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (url.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: () => esPdf ? abrirEnlace(context, url) : verImagenes(context, [NetworkImage(url)], titulo: titulo),
                  icon: Icon(esPdf ? Icons.picture_as_pdf_rounded : Icons.zoom_in_rounded, size: 17),
                  label: const Text('Ver'),
                ),
              FilledButton.icon(
                key: ValueKey('mc_exp_subir_$slot'),
                style: FilledButton.styleFrom(backgroundColor: p.tint),
                onPressed: ocupado ? null : () => _subirSlotExpediente(slot, esPdf: esPdf, titulo: titulo),
                icon: ocupado
                    ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : Icon(esPdf ? Icons.upload_file_rounded : Icons.add_a_photo_rounded, size: 17),
                label: Text(ocupado ? 'Subiendo…' : (archivo != null ? 'Reemplazar' : (esPdf ? 'Elegir PDF' : 'Subir foto'))),
              ),
              if (archivo != null)
                OutlinedButton.icon(
                  key: ValueKey('mc_exp_quitar_$slot'),
                  style: OutlinedButton.styleFrom(foregroundColor: p.redInk),
                  onPressed: ocupado ? null : () => _eliminarSlotExpediente(slot, titulo),
                  icon: const Icon(Icons.delete_outline_rounded, size: 17),
                  label: const Text('Quitar'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _dato(FcPaleta p, String k, String v, {bool ultimo = false}) => Padding(
        padding: EdgeInsets.only(bottom: ultimo ? 0 : 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 102, child: Text(k, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: p.label2))),
            Expanded(child: Text(v, style: TextStyle(fontSize: 14, color: p.label))),
          ],
        ),
      );

  /// Pestaña «Facturas» con paridad completa respecto a la herramienta de Mis clientes:
  /// resumen por cobrar + exportación de estado de cuenta en PDF, filtros rápidos con
  /// conteos, aviso de descuento perdido en cada tarjeta, saldo pendiente + abonado, y
  /// toque en cualquier factura para abrir productos con foto, descuento y cobros (saltando
  /// a la ficha del cobro).
  Widget _tabFacturas(Map<String, dynamic> d, FcPaleta p) {
    final cli = aMapa(d['cliente']);
    final nombreCliente = aTexto(cli['nombre']).isNotEmpty ? aTexto(cli['nombre']) : widget.nombreInicial;
    final pend = aListaDeMapas(d['facturas']);
    final pag = aListaDeMapas(d['facturas_pagadas']);
    final vencidas = pend.where((f) => aTexto(f['estado']) == 'vencida' || aInt(f['dias_vencidos']) > 0).toList();
    final vigentes = pend.where((f) => aTexto(f['estado']) == 'vigente' && aInt(f['dias_vencidos']) <= 0).toList();
    final deuda = aNum(d['deuda']);

    final lista = switch (_facFiltro) {
      'vencida' => vencidas,
      'vigente' => vigentes,
      'pagada' => pag,
      _ => [...pend, ...pag],
    };

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
      children: [
        FcGrupo(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          pend.isEmpty ? 'ESTADO DE CUENTA' : 'POR COBRAR (${pend.length} ${pend.length == 1 ? 'FACTURA' : 'FACTURAS'})',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.4, color: p.label2, fontFeatures: fcTabular),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          pend.isEmpty ? 'Sin saldo pendiente' : _dinero(deuda, widget.moneda),
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: pend.isEmpty ? p.greenInk : p.redInk,
                            fontFeatures: fcTabular,
                          ),
                        ),
                      ],
                    ),
                  ),
                  FilledButton.tonalIcon(
                    key: const ValueKey('mc_fac_estado_cuenta'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 42),
                      backgroundColor: p.tintSoft,
                      foregroundColor: p.tint,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                    ),
                    onPressed: _bajandoEstadoCuenta ? null : () => _exportarEstadoCuentaPdf(nombreCliente),
                    icon: _bajandoEstadoCuenta
                        ? SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: p.tint))
                        : const Icon(Icons.picture_as_pdf_rounded, size: 18),
                    label: const Text('Estado PDF', style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Toca cualquier factura para ver los productos con foto, sus cobros y si conservó o perdió su descuento.',
                style: TextStyle(fontSize: 12.5, color: p.label2),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final (k, lbl) in [
                ('todas', 'Todas (${pend.length + pag.length})'),
                ('vencida', 'Vencidas (${vencidas.length})'),
                ('vigente', 'Vigentes (${vigentes.length})'),
                ('pagada', 'Pagadas (${pag.length})'),
              ]) ...[
                Padding(
                  padding: const EdgeInsets.only(right: 7),
                  child: Material(
                    color: _facFiltro == k ? p.tint : p.fill,
                    borderRadius: BorderRadius.circular(999),
                    child: InkWell(
                      key: ValueKey('mc_fac_filtro_$k'),
                      borderRadius: BorderRadius.circular(999),
                      onTap: () => setState(() => _facFiltro = k),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 38),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
                          child: Center(
                            child: Text(
                              lbl,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: _facFiltro == k ? FontWeight.w700 : FontWeight.w600,
                                color: _facFiltro == k ? Colors.white : p.label,
                                fontFeatures: fcTabular,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (lista.isEmpty)
          FcGrupo(
            padding: const EdgeInsets.all(24),
            child: Text(
              'Sin facturas para este filtro.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: p.label2),
            ),
          )
        else
          for (final f in lista) _tarjetaFacturaInteractiva(f, p, nombreCliente),
      ],
    );
  }

  Widget _tarjetaFacturaInteractiva(Map<String, dynamic> f, FcPaleta p, String nombreCliente) {
    final txId = aInt(f['id']) > 0 ? aInt(f['id']) : aInt(f['tx']);
    final tipo = aTexto(f['tipo']).isNotEmpty ? aTexto(f['tipo']) : 'Factura';
    final numTxt = aTexto(f['numero']).isNotEmpty ? aTexto(f['numero']) : aTexto(f['invoice_no']);
    final total = aNum(f['total']);
    final saldo = f.containsKey('saldo') ? aNum(f['saldo']) : (aTexto(f['estado']) == 'pagada' ? 0.0 : total);
    final pagado = f.containsKey('pagado')
        ? aNum(f['pagado'])
        : (f.containsKey('abonado') ? aNum(f['abonado']) : (total - saldo).clamp(0.0, total));
    final pagada = saldo <= 0.009 || aTexto(f['estado']) == 'pagada';
    final diasV = aInt(f['dias_vencidos']);
    final vencida = !pagada && (aTexto(f['estado']) == 'vencida' || diasV > 0);
    final dtoPerdido = f['descuento_perdido'] is Map ? aMapa(f['descuento_perdido']) : null;
    final fecha = aTexto(f['fecha']);
    final vence = aTexto(f['vence']);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: FcGrupo(
        padding: EdgeInsets.zero,
        child: InkWell(
          key: txId > 0 ? ValueKey('mc_fac_$txId') : null,
          borderRadius: BorderRadius.circular(16),
          onTap: txId > 0 ? () => _abrirDetalleFactura(f, nombreCliente) : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(15, 13, 13, 13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: pagada ? p.greenSoft : (vencida ? p.redSoft : p.tintSoft),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        pagada ? Icons.task_alt_rounded : Icons.receipt_long_rounded,
                        size: 18,
                        color: pagada ? p.greenInk : (vencida ? p.redInk : p.tint),
                      ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '$tipo $numTxt'.trim(),
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: p.label, fontFeatures: fcTabular),
                          ),
                          Text(
                            [
                              if (fecha.isNotEmpty) fechaErp(fecha),
                              if (vence.isNotEmpty && !pagada) 'Vence ${fechaErp(vence)}',
                            ].join(' · '),
                            style: TextStyle(fontSize: 12, color: p.label2, fontFeatures: fcTabular),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          _dinero(total > 0 ? total : saldo, widget.moneda),
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: p.label, fontFeatures: fcTabular),
                        ),
                        Text('Total', style: TextStyle(fontSize: 11.5, color: p.label2)),
                      ],
                    ),
                    if (txId > 0) ...[
                      const SizedBox(width: 4),
                      Icon(Icons.chevron_right_rounded, size: 20, color: p.label3),
                    ],
                  ],
                ),
                if (dtoPerdido != null && aNum(dtoPerdido['monto']) > 0.004) ...[
                  const SizedBox(height: 9),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: p.redSoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.sell_outlined, size: 15, color: p.redInk),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '${aTexto(dtoPerdido['titulo']).isEmpty ? 'Se le perdió el descuento' : aTexto(dtoPerdido['titulo'])} (${_dinero(dtoPerdido['monto'], widget.moneda)})',
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.redInk, fontFeatures: fcTabular),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Divider(height: 1, thickness: 0.6, color: p.sep),
                const SizedBox(height: 9),
                Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 5,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _PastillaSemantica(
                            texto: pagada
                                ? 'Pagada'
                                : (vencida ? 'Vencida ${diasV > 0 ? '$diasV d' : ''}'.trim() : 'Vigente'),
                            fondo: pagada ? p.greenSoft : (vencida ? p.redSoft : p.orangeSoft),
                            letra: pagada ? p.greenInk : (vencida ? p.redInk : p.orangeInk),
                          ),
                          if (!pagada)
                            Text(
                              'Faltan ${_dinero(saldo, widget.moneda)} por pagar${pagado > 0.009 ? ' · abonado ${_dinero(pagado, widget.moneda)}' : ''}',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: p.redInk,
                                fontFeatures: fcTabular,
                              ),
                            )
                          else if (pagado > 0.009)
                            Text(
                              'Cobrado ${_dinero(pagado, widget.moneda)}',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: p.greenInk,
                                fontFeatures: fcTabular,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (txId > 0)
                      Text(
                        'Ver detalle',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.tint),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _tabVisitas(Map<String, dynamic> d, FcPaleta p) {
    final visitas = aListaDeMapas(d['visitas']);
    if (visitas.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('No hay visitas registradas para este cliente.', style: TextStyle(color: p.label2)),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
      itemCount: visitas.length,
      itemBuilder: (_, i) {
        final v = visitas[i];
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: FcGrupo(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${aTexto(v['fecha'])} · ${aTexto(v['tipo'])}',
                        style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: p.label),
                      ),
                    ),
                    if (v['porcentaje'] != null)
                      _PastillaSemantica(texto: '${aInt(v['porcentaje'])}%', fondo: p.tintSoft, letra: p.tint)
                    else if (aTexto(v['resultado']).isNotEmpty)
                      _PastillaSemantica(texto: aTexto(v['resultado']), fondo: p.fill, letra: p.label2),
                  ],
                ),
                if (aTexto(v['quien']).isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('Por: ${aTexto(v['quien'])}', style: TextStyle(fontSize: 12.5, color: p.label2)),
                  ),
                if (aTexto(v['observacion']).isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: Text(aTexto(v['observacion']), style: TextStyle(fontSize: 13.5, color: p.label)),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _tabGestiones(Map<String, dynamic> d, FcPaleta p) {
    final puedeGestionar = aBool(d['puede_gestionar']);
    final gestiones = aListaDeMapas(d['gestiones']);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
      children: [
        if (puedeGestionar) ...[
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  key: const ValueKey('mc_btn_gestion'),
                  style: FilledButton.styleFrom(
                    backgroundColor: p.tint,
                    minimumSize: const Size(0, 46),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                  ),
                  onPressed: _abrirFormGestion,
                  child: const Text('Registrar gestión', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  key: const ValueKey('mc_btn_analisis'),
                  style: FilledButton.styleFrom(
                    backgroundColor: _morado,
                    minimumSize: const Size(0, 46),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                  ),
                  onPressed: _abrirFormAnalisis,
                  child: const Text('Análisis de CxC', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
        ],
        Text(
          'GESTIONES Y ANÁLISIS (${gestiones.length})',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.4, color: p.label2, fontFeatures: fcTabular),
        ),
        const SizedBox(height: 8),
        if (gestiones.isEmpty)
          FcGrupo(
            padding: const EdgeInsets.all(16),
            child: Text('Sin gestiones registradas.', style: TextStyle(color: p.label2)),
          )
        else
          ...gestiones.map((g) {
            final esAn = aBool(g['es_analisis']);
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: FcGrupo(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      esAn ? aTexto(g['motivo_nombre']) : '${aTexto(g['motivo_nombre'])} · ${aTexto(g['resultado_nombre'])}',
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: p.label),
                    ),
                    Text('${aTexto(g['fecha'])} · ${aTexto(g['quien'])}', style: TextStyle(fontSize: 12, color: p.label2)),
                    if (esAn && aTexto(g['obs_vendedor']).isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: Text('Vendedor: ${aTexto(g['obs_vendedor'])}', style: TextStyle(fontSize: 13.5, color: p.label)),
                      ),
                    if (esAn && aTexto(g['obs_direccion']).isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text('Dirección: ${aTexto(g['obs_direccion'])}', style: TextStyle(fontSize: 13.5, color: p.label)),
                      ),
                    if (!esAn && aTexto(g['observacion']).isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 5),
                        child: Text(aTexto(g['observacion']), style: TextStyle(fontSize: 13.5, color: p.label)),
                      ),
                  ],
                ),
              ),
            );
          }),
        const SizedBox(height: 18),
        Text(
          'HISTÓRICO DEL CLIENTE',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.4, color: p.label2),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: p.redInk,
                  minimumSize: const Size(0, 44),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: () => _descargarYAbrir(
                  context,
                  widget.api,
                  Uri.parse('$apiBase/mi-panel/mis-clientes/${widget.clienteId}/historico/exportar/pdf'),
                  'historico_${widget.clienteId}.pdf',
                  excel: false,
                  custom: widget.exportarArchivo,
                ),
                icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
                label: const Text('Histórico PDF', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: p.greenInk,
                  minimumSize: const Size(0, 44),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: () => _descargarYAbrir(
                  context,
                  widget.api,
                  Uri.parse('$apiBase/mi-panel/mis-clientes/${widget.clienteId}/historico/exportar/excel'),
                  'historico_${widget.clienteId}.xlsx',
                  excel: true,
                  custom: widget.exportarArchivo,
                ),
                icon: const Icon(Icons.table_chart_outlined, size: 18),
                label: const Text('Histórico Excel', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (!_histCargado)
          OutlinedButton(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
            onPressed: () => _cargarHistorico(),
            child: const Text('Cargar histórico'),
          )
        else if (_histEventos.isEmpty)
          FcGrupo(
            padding: const EdgeInsets.all(16),
            child: Text('Sin movimientos registrados.', style: TextStyle(color: p.label2)),
          )
        else ...[
          ..._histEventos.map((e) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: FcGrupo(
                  padding: const EdgeInsets.all(13),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(child: Text(aTexto(e['titulo']), style: TextStyle(fontWeight: FontWeight.w700, color: p.label))),
                          if (e['monto'] != null)
                            Text(
                              _dinero(e['monto'], widget.moneda),
                              style: TextStyle(fontWeight: FontWeight.w700, color: p.label, fontFeatures: fcTabular),
                            ),
                        ],
                      ),
                      Text(
                        '${aTexto(e['fecha'])}${aTexto(e['usuario']).isNotEmpty ? ' · ${aTexto(e['usuario'])}' : ''}',
                        style: TextStyle(fontSize: 12, color: p.label2),
                      ),
                      if (aTexto(e['detalle']).isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(aTexto(e['detalle']), style: TextStyle(fontSize: 13, color: p.label)),
                        ),
                    ],
                  ),
                ),
              )),
          if (_histHayMas)
            OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
              onPressed: () {
                _histPagina++;
                _cargarHistorico(mas: true);
              },
              child: const Text('Cargar más movimientos'),
            ),
        ],
      ],
    );
  }
}

/// Abre la hoja modal Apple HIG de detalle de factura / pedido dentro de «Mis Clientes»:
/// - Cifras clave (`Total`, `Abonado`, `Debe` / `Pagada`) + exportación en PDF.
/// - Tarjeta de descuento (`TarjetaDescuentoFactura`, incluyendo «Se le perdió el descuento» e historial).
/// - Productos con foto (`FotoProducto`), SKU, cantidad, precio, descuento en $ y % y subtotal.
/// - Cobros y movimientos (`panelHistoriaFactura`) con salto directo a `DetalleCobroPantalla` al tocar un cobro.
Future<void> verDocumentoMisClientes(
  BuildContext context,
  Api api, {
  required int clienteId,
  required int transaccionId,
  String numeroInicial = '',
  String nombreCliente = '',
  String moneda = r'$',
  ExportarMisClientesFn? exportarArchivo,
}) {
  final p = FcPaleta.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: p.card,
    builder: (_) => _HojaDocumentoMisClientes(
      api: api,
      clienteId: clienteId,
      transaccionId: transaccionId,
      numeroInicial: numeroInicial,
      nombreCliente: nombreCliente,
      monedaRespaldo: moneda,
      exportarArchivo: exportarArchivo,
    ),
  );
}

class _HojaDocumentoMisClientes extends StatefulWidget {
  const _HojaDocumentoMisClientes({
    required this.api,
    required this.clienteId,
    required this.transaccionId,
    required this.numeroInicial,
    required this.nombreCliente,
    required this.monedaRespaldo,
    this.exportarArchivo,
  });

  final Api api;
  final int clienteId;
  final int transaccionId;
  final String numeroInicial;
  final String nombreCliente;
  final String monedaRespaldo;
  final ExportarMisClientesFn? exportarArchivo;

  @override
  State<_HojaDocumentoMisClientes> createState() => _HojaDocumentoMisClientesState();
}

class _HojaDocumentoMisClientesState extends State<_HojaDocumentoMisClientes> {
  Map<String, dynamic>? _d;
  String? _error;
  bool _bajandoPdf = false;
  String _vista = 'todo'; // 'todo' | 'prod' | 'mov'

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() => _error = null);
    try {
      Map<String, dynamic> r;
      try {
        r = exigirExito(await widget.api.get('/mi-panel/mis-clientes/${widget.clienteId}/documento/${widget.transaccionId}'));
      } on ApiError catch (e) {
        if (e.status == 404) {
          r = exigirExito(await widget.api.get('/rutas/chat/documento/${widget.transaccionId}'));
        } else {
          rethrow;
        }
      }
      if (mounted) setState(() => _d = r);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.sinRed ? 'Sin conexión: no se pudo abrir la factura.' : e.mensaje);
    } catch (_) {
      if (mounted) setState(() => _error = 'No se pudo cargar la factura.');
    }
  }

  Future<void> _exportarPdf(Map<String, dynamic> doc, String cliente) async {
    if (_bajandoPdf) return;
    setState(() => _bajandoPdf = true);
    final hoy = DateTime.now();
    final fecha = '${hoy.day.toString().padLeft(2, '0')}-${hoy.month.toString().padLeft(2, '0')}-${hoy.year}';
    final tipo = aTexto(doc['tipo']).isNotEmpty ? aTexto(doc['tipo']) : 'Factura';
    final numTxt = aTexto(doc['numero']).isNotEmpty ? aTexto(doc['numero']) : widget.numeroInicial;
    final titulo = '$tipo $numTxt'.trim();
    final limpioCli = (cliente.isEmpty ? 'cliente' : cliente).replaceAll(RegExp(r'[\\/:*?"<>|]+'), ' ').trim();
    await _descargarYAbrir(
      context,
      widget.api,
      Uri.parse('$apiBase/mi-panel/mis-clientes/${widget.clienteId}/documento/${widget.transaccionId}/pdf'),
      '$titulo - $limpioCli - $fecha.pdf',
      excel: false,
      custom: widget.exportarArchivo,
    );
    if (mounted) setState(() => _bajandoPdf = false);
  }

  @override
  Widget build(BuildContext context) {
    final p = FcPaleta.of(context);
    final d = _d;
    final doc = d == null
        ? const <String, dynamic>{}
        : (d['documento'] is Map ? aMapa(d['documento']) : aMapa(d['factura']));
    final lineas = d == null ? const <Map<String, dynamic>>[] : aListaDeMapas(d['lineas']);
    final pagos = d == null ? const <Map<String, dynamic>>[] : aListaDeMapas(d['pagos']);
    final pasos = d == null ? const <Map<String, dynamic>>[] : aListaDeMapas(d['pasos']);
    final descuento = d != null && d['descuento'] is Map ? aMapa(d['descuento']) : null;
    final historiaItems = d != null && d['historia'] is Map
        ? aListaDeMapas(aMapa(d['historia'])['items'])
        : const <Map<String, dynamic>>[];
    final nota = aTexto(d?['nota']).isNotEmpty ? aTexto(d?['nota']) : aTexto(doc['notas']);
    final moneda = aTexto(d?['moneda']).isNotEmpty ? aTexto(d?['moneda']) : widget.monedaRespaldo;

    final tipo = aTexto(doc['tipo']).isNotEmpty ? aTexto(doc['tipo']) : 'Factura';
    final numTxt = aTexto(doc['numero']).isNotEmpty ? aTexto(doc['numero']) : widget.numeroInicial;
    final clienteNom = aTexto(aMapa(d?['cliente'])['nombre']).isNotEmpty
        ? aTexto(aMapa(d?['cliente'])['nombre'])
        : widget.nombreCliente;
    final sub = [
      if (clienteNom.isNotEmpty) clienteNom,
      if (aTexto(doc['sede']).isNotEmpty) aTexto(doc['sede']),
      if (aTexto(doc['fecha']).isNotEmpty) fechaErp(aTexto(doc['fecha'])),
    ].join(' · ');

    final total = aNum(doc['total']);
    final abonado = doc.containsKey('abonado') ? aNum(doc['abonado']) : aNum(doc['pagado']);
    final saldo = aNum(doc['saldo']);
    final pagada = saldo <= 0.005;
    final nMov = historiaItems.isNotEmpty ? historiaItems.length : pagos.length;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.90),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Cabecera de hoja modal con botón explícito de cerrar (Apple HIG sheets.md)
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 12, 10),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: pagada ? p.greenSoft : p.tintSoft,
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(
                      pagada ? Icons.task_alt_rounded : Icons.receipt_long_rounded,
                      color: pagada ? p.greenInk : p.tint,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$tipo $numTxt'.trim(),
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: p.label, fontFeatures: fcTabular),
                        ),
                        if (sub.isNotEmpty)
                          Text(
                            sub,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5, color: p.label2),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cerrar',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close_rounded, color: p.label2),
                  ),
                ],
              ),
            ),
            Divider(height: 1, thickness: 0.75, color: p.sep),
            if (d == null)
              CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)
            else
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                  children: [
                    // 3 KPIs tabulares: Total · Abonado · Debe / Pagada
                    Row(
                      children: [
                        _kpiFactura(p, 'Total', _dinero(total, moneda), p.label),
                        const SizedBox(width: 8),
                        _kpiFactura(p, 'Abonado', _dinero(abonado, moneda), abonado > 0.004 ? p.greenInk : p.label2),
                        const SizedBox(width: 8),
                        _kpiFactura(
                          p,
                          pagada ? 'Estado' : 'Debe',
                          pagada ? 'Pagada' : _dinero(saldo, moneda),
                          pagada ? p.greenInk : p.redInk,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    FilledButton.icon(
                      key: const ValueKey('mc_doc_pdf'),
                      onPressed: _bajandoPdf ? null : () => _exportarPdf(doc, clienteNom),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(46),
                        backgroundColor: p.tint,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                      ),
                      icon: _bajandoPdf
                          ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white))
                          : const Icon(Icons.picture_as_pdf_rounded, size: 19),
                      label: Text(
                        _bajandoPdf ? 'Preparando el PDF…' : 'Descargar ${tipo.toLowerCase()} en PDF',
                        style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                    if (pasos.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: p.bg,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: p.sep, width: 0.75),
                        ),
                        child: Column(
                          children: [
                            for (final paso in pasos)
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 3),
                                child: Row(
                                  children: [
                                    Icon(
                                      paso['hecho'] == true
                                          ? Icons.check_circle_rounded
                                          : (paso['actual'] == true ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded),
                                      size: 18,
                                      color: paso['hecho'] == true ? p.greenInk : (paso['actual'] == true ? p.tint : p.label3),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        '${aTexto(paso['label'])}${aTexto(paso['fecha']).isEmpty ? '' : ' · ${fechaErp(aTexto(paso['fecha']))}'}${aTexto(paso['quien']).isEmpty ? '' : ' · ${aTexto(paso['quien'])}'}',
                                        style: TextStyle(fontSize: 13, color: p.label),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                    // Tarjeta de descuento (activo o perdido con su historial paso a paso)
                    if (descuento != null)
                      TarjetaDescuentoFactura(
                        key: ValueKey('mc_dto_${widget.transaccionId}'),
                        d: descuento,
                      ),
                    const SizedBox(height: 14),
                    // Control segmentado iOS: Todo | Productos | Cobros
                    Container(
                      padding: const EdgeInsets.all(3.5),
                      decoration: BoxDecoration(
                        color: p.fill,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          _segmentoDetalle(p, 'todo', 'Todo', clave: const ValueKey('mc_doc_seg_todo')),
                          _segmentoDetalle(
                            p,
                            'prod',
                            lineas.isEmpty ? 'Productos' : 'Productos (${lineas.length})',
                            clave: const ValueKey('mc_doc_seg_prod'),
                          ),
                          _segmentoDetalle(
                            p,
                            'mov',
                            nMov == 0 ? 'Cobros' : 'Cobros ($nMov)',
                            clave: const ValueKey('mc_doc_seg_mov'),
                          ),
                        ],
                      ),
                    ),
                    if (_vista == 'todo' || _vista == 'prod') ...[
                      const SizedBox(height: 14),
                      Text(
                        aBool(doc['es_pedido']) ? 'PRODUCTOS DEL PEDIDO' : 'PRODUCTOS FACTURADOS',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.4, color: p.label2),
                      ),
                      const SizedBox(height: 8),
                      if (lineas.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Text('Este documento no incluye detalle de productos.', textAlign: TextAlign.center, style: TextStyle(color: p.label2)),
                        )
                      else
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
                          decoration: BoxDecoration(
                            color: p.bg,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: p.sep, width: 0.75),
                          ),
                          child: Column(
                            children: [
                              for (var i = 0; i < lineas.length; i++) ...[
                                if (i > 0) Divider(height: 1, thickness: 0.6, color: p.sep),
                                _lineaProductoFactura(p, lineas[i], moneda),
                              ],
                            ],
                          ),
                        ),
                      const SizedBox(height: 10),
                      _desgloseTotalesFactura(p, doc, moneda),
                    ],
                    if (_vista == 'todo' || _vista == 'mov') ...[
                      const SizedBox(height: 16),
                      Text(
                        'COBROS Y MOVIMIENTOS',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.4, color: p.label2),
                      ),
                      const SizedBox(height: 8),
                      if (historiaItems.isNotEmpty)
                        ...panelHistoriaFactura(
                          historiaItems,
                          alAbrirCobro: (cobroId) => abrirFichaDeCobro(context, widget.api, cobroId),
                        )
                      else if (pagos.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.all(13),
                          decoration: BoxDecoration(
                            color: p.bg,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: p.sep, width: 0.75),
                          ),
                          child: Column(
                            children: [
                              for (var i = 0; i < pagos.length; i++) ...[
                                if (i > 0) Divider(height: 14, thickness: 0.6, color: p.sep),
                                Row(
                                  children: [
                                    Icon(
                                      pagos[i]['devolucion'] == true ? Icons.undo_rounded : Icons.check_circle_outline_rounded,
                                      size: 18,
                                      color: pagos[i]['devolucion'] == true ? p.redInk : p.greenInk,
                                    ),
                                    const SizedBox(width: 9),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(aTexto(pagos[i]['metodo']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: p.label)),
                                          Text(
                                            [
                                              fechaErp(aTexto(pagos[i]['fecha'])),
                                              if (aTexto(pagos[i]['referencia']).isNotEmpty) 'Ref ${aTexto(pagos[i]['referencia'])}',
                                            ].join(' · '),
                                            style: TextStyle(fontSize: 12, color: p.label2, fontFeatures: fcTabular),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Text(
                                      '${pagos[i]['devolucion'] == true ? '+' : '−'}${_dinero(pagos[i]['monto'], moneda)}',
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: pagos[i]['devolucion'] == true ? p.redInk : p.greenInk,
                                        fontFeatures: fcTabular,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        )
                      else
                        Container(
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            color: p.bg,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Text(
                            'Todavía no registra cobros ni movimientos.',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 13.5, color: p.label2),
                          ),
                        ),
                    ],
                    if (nota.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(13),
                        decoration: BoxDecoration(
                          color: p.bg,
                          borderRadius: BorderRadius.circular(13),
                          border: Border.all(color: p.sep, width: 0.75),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Nota de la venta', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: p.label2)),
                            const SizedBox(height: 3),
                            Text(nota, style: TextStyle(fontSize: 13.5, height: 1.4, color: p.label)),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _kpiFactura(FcPaleta p, String titulo, String valor, Color colorValor) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 9),
        decoration: BoxDecoration(
          color: p.bg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: p.sep, width: 0.75),
        ),
        child: Column(
          children: [
            Text(titulo, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.label2)),
            const SizedBox(height: 3),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                valor,
                style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: colorValor, fontFeatures: fcTabular),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _segmentoDetalle(FcPaleta p, String valor, String texto, {Key? clave}) {
    final activo = _vista == valor;
    return Expanded(
      child: GestureDetector(
        key: clave,
        onTap: () => setState(() => _vista = valor),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          constraints: const BoxConstraints(minHeight: 38),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: activo ? p.card : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
            boxShadow: activo && !p.oscuro
                ? const [BoxShadow(color: Color(0x140F172A), blurRadius: 6, offset: Offset(0, 2))]
                : null,
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              texto,
              style: TextStyle(
                fontSize: 13,
                fontWeight: activo ? FontWeight.w700 : FontWeight.w600,
                color: activo ? p.tint : p.label2,
                fontFeatures: fcTabular,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _lineaProductoFactura(FcPaleta p, Map<String, dynamic> l, String moneda) {
    final producto = aTexto(l['producto']);
    final sku = aTexto(l['sku']).isNotEmpty ? aTexto(l['sku']) : aTexto(l['codigo']);
    final descuento = aNum(l['descuento']);
    final pct = pctDeLineaFactura(l);
    final devuelto = aNum(l['devuelto']);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FotoProducto(aTexto(l['imagen']), lado: 50, nombre: producto),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(producto, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.25, color: p.label)),
                const SizedBox(height: 2),
                Text(
                  [
                    if (sku.isNotEmpty) sku,
                    '${cantidad(l['cantidad'])}${aTexto(l['unidad']).isNotEmpty ? ' ${aTexto(l['unidad'])}' : ''} × ${_dinero(l['precio'], moneda)}',
                  ].join(' · '),
                  style: TextStyle(fontSize: 12.5, color: p.label2, fontFeatures: fcTabular),
                ),
                if (descuento > 0.004 || (pct != null && pct > 0))
                  Container(
                    margin: const EdgeInsets.only(top: 5),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: p.greenSoft,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.sell_outlined, size: 13, color: p.greenInk),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            descuento > 0.004
                                ? 'Descuento −${_dinero(descuento, moneda)}${pct == null ? '' : ' (${porcentajeVe(pct)})'}'
                                : 'Descuento ${porcentajeVe(pct!)}',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.greenInk, fontFeatures: fcTabular),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (devuelto > 0.0001)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Devuelto: ${cantidad(devuelto)}',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.orangeInk, fontFeatures: fcTabular),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Text(
            _dinero(l['subtotal'], moneda),
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.label, fontFeatures: fcTabular),
          ),
        ],
      ),
    );
  }

  Widget _desgloseTotalesFactura(FcPaleta p, Map<String, dynamic> doc, String moneda) {
    final dtoCab = aNum(doc['descuento']);
    final base = aNum(doc['subtotal']);
    final imp = aNum(doc['impuesto']);
    final env = aNum(doc['envio']);
    final total = aNum(doc['total']);
    final abon = doc.containsKey('abonado') ? aNum(doc['abonado']) : aNum(doc['pagado']);
    final saldo = aNum(doc['saldo']);

    Widget fila(String k, String v, {bool fuerte = false, Color? color}) {
      final st = TextStyle(
        fontSize: fuerte ? 15 : 13.5,
        fontWeight: fuerte ? FontWeight.w800 : FontWeight.w500,
        color: color ?? (fuerte ? p.label : p.label2),
        fontFeatures: fcTabular,
      );
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2.5),
        child: Row(
          children: [
            Expanded(child: Text(k, style: st)),
            Text(v, style: st.copyWith(fontWeight: fuerte ? FontWeight.w800 : FontWeight.w700, color: color ?? p.label)),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: p.bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.sep, width: 0.75),
      ),
      child: Column(
        children: [
          if (dtoCab > 0.004)
            fila(
              'Descuento',
              '−${_dinero(dtoCab, moneda)}${base > 0.004 ? ' (${porcentajeVe(dtoCab / base * 100)})' : ''}',
              color: p.greenInk,
            ),
          if (imp > 0.004) fila('Impuesto', _dinero(imp, moneda)),
          if (env > 0.004) fila('Envío', _dinero(env, moneda)),
          fila('Total facturado', _dinero(total, moneda), fuerte: true),
          fila('Abonado', _dinero(abon, moneda), color: abon > 0.004 ? p.greenInk : null),
          Divider(height: 12, thickness: 0.6, color: p.sep),
          fila(
            saldo > 0.005 ? 'Falta por pagar' : 'Estado',
            saldo > 0.005 ? _dinero(saldo, moneda) : 'Pagada',
            fuerte: true,
            color: saldo > 0.005 ? p.redInk : p.greenInk,
          ),
        ],
      ),
    );
  }
}
