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
import '../modelos/mensaje.dart' show formatoMonto;
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/apariencia.dart';
import '../ui/camara.dart';
import '../ui/ficha_comun.dart';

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

const _teal = Color(0xFF0F766E);
const _rojo = Color(0xFFB91C1C);
const _verde = Color(0xFF15803D);
const _ambar = Color(0xFF92400E);
const _azul = Color(0xFF1D4ED8);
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
  final origen = await showModalBottomSheet<ImageSource>(
    context: context,
    showDragHandle: true,
    backgroundColor: pal.tarjeta,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(titulo, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: pal.tinta)),
            const SizedBox(height: 10),
            ListTile(
              leading: const Icon(Icons.photo_camera_rounded),
              title: const Text('Tomar foto con la cámara'),
              onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_rounded),
              title: const Text('Elegir de la galería'),
              onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
            ),
          ],
        ),
      ),
    ),
  );
  if (origen == null || !context.mounted) return null;
  try {
    final XFile? x = origen == ImageSource.camera
        ? await tomarFotoEnLaApp(context, lado: 1600, calidad: 72)
        : await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, maxHeight: 1600, imageQuality: 72);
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

/// «Mis Clientes» en Mi panel de la app nativa:
/// cartera según `App\Cxc2\Alcance`, búsqueda, filtros multi-selección cruzados
/// (incluyendo «Con ficha», «Sin ficha» y «Falta fotos / expediente»), ordenamiento,
/// creación de clientes nuevos (sin ficha / con ficha), carga de fotos y expediente,
/// KPIs, exportación PDF/Excel y ficha completa (teléfono en texto plano, SIN
/// botones ni enlaces de Llamar o WhatsApp).
class MisClientesPanelPantalla extends StatefulWidget {
  const MisClientesPanelPantalla({
    super.key,
    required this.api,
    this.exportarArchivo,
    this.elegirArchivo,
  });

  final Api api;
  final ExportarMisClientesFn? exportarArchivo;
  final ElegirArchivoMisClientesFn? elegirArchivo;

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

  Future<void> _abrirMultiFiltro({
    required String titulo,
    required List<({String id, String label, int? count})> opciones,
    required List<String> actuales,
    required ValueChanged<List<String>> alAplicar,
  }) async {
    final temp = Set<String>.from(actuales);
    final ok = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: pal.tarjeta,
      builder: (hoja) => StatefulBuilder(
        builder: (ctx, setH) => ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(hoja).height * 0.8),
          child: SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Row(
                    children: [
                      Expanded(child: Text(titulo, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.tinta))),
                      TextButton(
                        onPressed: () => setH(temp.clear),
                        child: const Text('Limpiar'),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: opciones.map((op) {
                      final sel = temp.contains(op.id);
                      return CheckboxListTile(
                        value: sel,
                        activeColor: _teal,
                        title: Text(op.label, style: TextStyle(fontSize: 14, color: pal.tinta)),
                        secondary: op.count != null
                            ? Text('${op.count}', style: TextStyle(fontWeight: FontWeight.w700, color: pal.gris))
                            : null,
                        onChanged: (v) => setH(() {
                          if (v == true) {
                            temp.add(op.id);
                          } else {
                            temp.remove(op.id);
                          }
                        }),
                      );
                    }).toList(),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: _teal, padding: const EdgeInsets.symmetric(vertical: 12)),
                      onPressed: () => Navigator.of(hoja).pop(true),
                      child: const Text('Aplicar', style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (ok == true) alAplicar(temp.toList());
  }

  Future<void> _abrirOrden() async {
    final elegido = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: pal.tarjeta,
      builder: (hoja) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: _ordenesCatalogo.entries.map((e) => ListTile(
            title: Text(e.value, style: TextStyle(fontWeight: e.key == _orden ? FontWeight.w800 : FontWeight.w500, color: pal.tinta)),
            trailing: e.key == _orden ? const Icon(Icons.check_rounded, color: _teal) : null,
            onTap: () => Navigator.of(hoja).pop(e.key),
          )).toList(),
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
      ),
    ));
    if (mounted) _cargarDatos(reiniciar: true);
  }

  @override
  Widget build(BuildContext context) {
    final vencidos30 = aInt(_conteos[_filtroAlerta]);
    final muestraAlerta = vencidos30 > 0 && !_filtrosSel.contains(_filtroAlerta);

    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(
        title: const Text('Mis Clientes'),
        backgroundColor: pal.pantalla(pal.superficie),
        actions: [
          IconButton(
            key: const ValueKey('mc_btn_pdf'),
            tooltip: 'Exportar PDF',
            onPressed: _exportando || _cargandoInicio ? null : () => _exportar(excel: false),
            icon: const Icon(Icons.picture_as_pdf_rounded, color: _rojo),
          ),
          IconButton(
            key: const ValueKey('mc_btn_excel'),
            tooltip: 'Exportar Excel',
            onPressed: _exportando || _cargandoInicio ? null : () => _exportar(excel: true),
            icon: const Icon(Icons.table_chart_outlined, color: _verde),
          ),
        ],
        bottom: (_cargandoLista || _exportando)
            ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2))
            : null,
      ),
      floatingActionButton: (_puedeCrearCliente && !_cargandoInicio && _error == null)
          ? FloatingActionButton.extended(
              key: const ValueKey('mc_btn_nuevo'),
              backgroundColor: _teal,
              foregroundColor: Colors.white,
              onPressed: _abrirNuevoCliente,
              icon: const Icon(Icons.person_add_alt_1_rounded),
              label: const Text('Nuevo', style: TextStyle(fontWeight: FontWeight.w800)),
            )
          : null,
      body: _cargandoInicio
          ? const CargandoFicha()
          : _error != null && _clientes.isEmpty
              ? CargandoFicha(error: _error, alReintentar: _cargarInicio)
              : RefreshIndicator(
                  onRefresh: () => _cargarDatos(reiniciar: true),
                  child: ListView(
                    padding: EdgeInsets.fromLTRB(12, 8, 12, _puedeCrearCliente ? 90 : 28),
                    children: [
                      _construirFiltros(),
                      if (muestraAlerta) _construirAlerta(vencidos30),
                      if (_resumen != null) _construirKpis(_resumen!),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                        child: Text(
                          '$_total ${_total == 1 ? 'cliente' : 'clientes'}',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.gris),
                        ),
                      ),
                      if (_clientes.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(24),
                          decoration: BoxDecoration(
                            color: pal.tarjeta,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: pal.claro(const Color(0xFFE2E8F0))),
                          ),
                          child: Text(
                            'Ningún cliente coincide con los filtros actuales.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: pal.gris),
                          ),
                        )
                      else
                        ..._clientes.map(_tarjetaCliente),
                      if (_pagina < _paginas)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: OutlinedButton(
                            onPressed: _cargandoLista
                                ? null
                                : () {
                                    _pagina++;
                                    _cargarDatos(reiniciar: false);
                                  },
                            child: Text(_cargandoLista ? 'Cargando…' : 'Cargar más clientes'),
                          ),
                        ),
                    ],
                  ),
                ),
    );
  }

  Widget _construirFiltros() {
    final activosF = _filtrosSel.where((e) => e != 'todos').toList();
    final etFiltro = activosF.isEmpty
        ? 'Estado: Todos'
        : (activosF.length == 1 ? 'Estado: ${_filtrosCatalogo[activosF.first] ?? activosF.first}' : 'Estado (${activosF.length})');
    final conFichaActivo = _filtrosSel.contains('con_ficha');
    final countConFicha = _conteos.containsKey('con_ficha') ? aInt(_conteos['con_ficha']) : null;

    return Container(
      padding: const EdgeInsets.all(10),
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: pal.claro(const Color(0xFFE2E8F0))),
      ),
      child: Column(
        children: [
          TextField(
            key: const ValueKey('mc_buscar'),
            controller: _buscarCtrl,
            decoration: InputDecoration(
              hintText: 'Buscar nombre, empresa, RIF o teléfono',
              prefixIcon: const Icon(Icons.search_rounded, size: 20),
              suffixIcon: _buscar.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close_rounded, size: 18),
                      onPressed: () {
                        _buscarCtrl.clear();
                        setState(() => _buscar = '');
                        _cargarDatos(reiniciar: true);
                      },
                    )
                  : null,
              isDense: true,
              filled: true,
              fillColor: pal.superficie,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
            ),
            onChanged: (v) {
              setState(() => _buscar = v);
              _debounce?.cancel();
              _debounce = Timer(const Duration(milliseconds: 350), () => _cargarDatos(reiniciar: true));
            },
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _chipAccion(
                  countConFicha != null ? 'Con ficha ($countConFicha)' : 'Con ficha',
                  clave: const ValueKey('mc_chip_con_ficha'),
                  activo: conFichaActivo,
                  colorActivo: _teal,
                  onTap: () {
                    setState(() {
                      _filtrosSel = conFichaActivo ? ['todos'] : ['con_ficha'];
                    });
                    _cargarDatos(reiniciar: true);
                  },
                ),
                const SizedBox(width: 6),
                _chipAccion(
                  etFiltro,
                  activo: activosF.isNotEmpty,
                  onTap: () => _abrirMultiFiltro(
                    titulo: 'Estado / Deuda / Ficha',
                    opciones: _filtrosCatalogo.entries
                        .map((e) => (id: e.key, label: e.value, count: _conteos.containsKey(e.key) ? aInt(_conteos[e.key]) : null))
                        .toList(),
                    actuales: _filtrosSel,
                    alAplicar: (vals) {
                      setState(() => _filtrosSel = (vals.isEmpty || vals.contains('todos')) ? ['todos'] : vals);
                      _cargarDatos(reiniciar: true);
                    },
                  ),
                ),
                const SizedBox(width: 6),
                _chipAccion(
                  _sinVisitaSel.isEmpty ? 'Sin visitar' : 'Sin visitar (${_sinVisitaSel.length})',
                  activo: _sinVisitaSel.isNotEmpty,
                  onTap: () {
                    final svC = aMapa(_conteos['sin_visita']);
                    _abrirMultiFiltro(
                      titulo: 'Sin visitar',
                      opciones: _sinVisitaCatalogo.entries
                          .map((e) => (id: e.key, label: aTexto(e.value['etiqueta']), count: svC.containsKey(e.key) ? aInt(svC[e.key]) : null))
                          .toList(),
                      actuales: _sinVisitaSel,
                      alAplicar: (vals) {
                        setState(() => _sinVisitaSel = vals);
                        _cargarDatos(reiniciar: true);
                      },
                    );
                  },
                ),
                if (_mostrarVendedores) ...[
                  const SizedBox(width: 6),
                  _chipAccion(
                    _vendedoresSel.isEmpty ? 'Vendedor' : 'Vendedor (${_vendedoresSel.length})',
                    activo: _vendedoresSel.isNotEmpty,
                    onTap: () => _abrirMultiFiltro(
                      titulo: 'Vendedor',
                      opciones: _vendedores
                          .map((v) => (id: '${aInt(v['id'])}', label: aTexto(v['nombre']), count: aInt(v['clientes'])))
                          .toList(),
                      actuales: _vendedoresSel.map((e) => '$e').toList(),
                      alAplicar: (vals) {
                        setState(() => _vendedoresSel = vals.map(int.parse).toList());
                        _cargarDatos(reiniciar: true);
                      },
                    ),
                  ),
                ],
                const SizedBox(width: 6),
                _chipAccion('Orden: ${_ordenesCatalogo[_orden] ?? _orden}', onTap: _abrirOrden),
                const SizedBox(width: 6),
                TextButton(
                  onPressed: _limpiarTodo,
                  child: const Text('Limpiar', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _chipAccion(
    String texto, {
    Key? clave,
    bool activo = false,
    Color? colorActivo,
    required VoidCallback onTap,
  }) {
    final bg = activo ? (colorActivo ?? pal.tinta) : pal.superficie;
    final fg = activo ? Colors.white : pal.tinta;
    final borde = activo ? (colorActivo ?? pal.tinta) : pal.claro(const Color(0xFFCBD5E1));
    return Material(
      key: clave,
      color: bg,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: borde),
          ),
          child: Text(
            texto,
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: fg),
          ),
        ),
      ),
    );
  }

  Widget _construirAlerta(int venc) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: pal.claro(const Color(0xFFFEE2E2)),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFECACA)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              venc == 1
                  ? '1 cliente pasa de $_diasAlerta días vencidos.'
                  : '$venc clientes pasan de $_diasAlerta días vencidos.',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(const Color(0xFF7F1D1D))),
            ),
          ),
          TextButton(
            onPressed: () {
              setState(() => _filtrosSel = [_filtroAlerta]);
              _cargarDatos(reiniciar: true);
            },
            style: TextButton.styleFrom(backgroundColor: _rojo, foregroundColor: Colors.white),
            child: const Text('Ver solo esos', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }

  Widget _construirKpis(Map<String, dynamic> r) {
    final fact = aNum(r['facturado']);
    final abon = aNum(r['abonado']);
    final pct = fact > 0 ? (abon * 100 / fact).round() : 0;
    final tocan = aInt(_conteos['toca_contactar']);

    Widget tile(String t, String n, String p, {Color? color, bool fuerte = false, String? filtro}) => Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: filtro == null
            ? null
            : () {
                setState(() => _filtrosSel = [filtro]);
                _cargarDatos(reiniciar: true);
              },
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: pal.tarjeta,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: fuerte ? const Color(0xFFF87171) : pal.claro(const Color(0xFFE2E8F0))),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: pal.gris)),
              const SizedBox(height: 2),
              Text(n, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: color ?? pal.tinta)),
              Text(p, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, color: pal.gris2)),
            ],
          ),
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        children: [
          Row(
            children: [
              tile('CLIENTES', '${aInt(r['clientes'])}', '${aInt(r['facturas'])} facturas', filtro: 'con_deuda'),
              const SizedBox(width: 6),
              tile('FACTURADO', _dinero(fact, _moneda), 'por cobrar', filtro: 'con_deuda'),
              const SizedBox(width: 6),
              tile('ABONADO', _dinero(abon, _moneda), '$pct% facturado', color: _verde, filtro: 'con_deuda'),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              tile('FALTA POR PAGAR', _dinero(r['falta'], _moneda), 'deuda del filtro', color: _rojo, fuerte: true, filtro: 'con_deuda'),
              const SizedBox(width: 6),
              tile('TOCA CONTACTAR', '$tocan', 'hoy o antes', color: tocan > 0 ? _rojo : null, filtro: 'toca_contactar'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _tarjetaCliente(Map<String, dynamic> c) {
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

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: alerta ? pal.claro(const Color(0xFFFFFBFB)) : pal.tarjeta,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _abrirFicha(aInt(c['id']), aTexto(c['nombre'])),
          child: Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: alerta ? const Color(0xFFFCA5A5) : pal.claro(const Color(0xFFE2E8F0))),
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
                          Text(aTexto(c['nombre']), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta)),
                          if (emp.isNotEmpty || rif.isNotEmpty)
                            Text([emp, rif].where((e) => e.isNotEmpty).join(' · '), style: TextStyle(fontSize: 12, color: pal.gris)),
                        ],
                      ),
                    ),
                    Text(
                      _dinero(deuda, _moneda),
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: deuda > 0.01 ? _rojo : pal.gris),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 5,
                  children: [
                    if (diasV != null)
                      Pastilla(
                        diasV > 0 ? 'Vencido $diasV d' : 'Al día',
                        fondo: alerta ? const Color(0xFFFEE2E2) : (diasV > 0 ? const Color(0xFFFEF3C7) : const Color(0xFFDCFCE7)),
                        letra: alerta ? _rojo : (diasV > 0 ? _ambar : _verde),
                      ),
                    if (muestraFicha)
                      Pastilla(
                        fichaCompleta
                            ? 'Ficha completa'
                            : (fichaExiste ? 'Ficha $fichaLlenos/$fichaTotal' : 'Sin ficha'),
                        fondo: fichaCompleta
                            ? const Color(0xFFDCFCE7)
                            : (fichaExiste ? const Color(0xFFFEF3C7) : const Color(0xFFF1F5F9)),
                        letra: fichaCompleta ? _verde : (fichaExiste ? _ambar : const Color(0xFF475569)),
                      ),
                    if (muestraExp)
                      Pastilla(
                        expCompleto ? 'Fotos/Exp $expListos/$expTotal' : 'Falta fotos ($expListos/$expTotal)',
                        fondo: expCompleto ? const Color(0xFFDCFCE7) : const Color(0xFFFEF3C7),
                        letra: expCompleto ? _verde : _ambar,
                      ),
                    Pastilla(
                      diasSV == null ? 'Nunca visitado' : 'Visita: ${aTexto(c['ultima_visita'])} ($diasSV d)',
                      fondo: diasSV != null && diasSV >= 15 ? const Color(0xFFFEF3C7) : const Color(0xFFF1F5F9),
                      letra: diasSV != null && diasSV >= 15 ? _ambar : const Color(0xFF475569),
                    ),
                    if (comp.isNotEmpty)
                      Pastilla(
                        '${aBool(c['toca_contactar']) ? 'Toca ' : 'Próx. '}$comp',
                        fondo: aBool(c['toca_contactar']) ? const Color(0xFFFEE2E2) : const Color(0xFFDBEAFE),
                        letra: aBool(c['toca_contactar']) ? _rojo : _azul,
                      ),
                  ],
                ),
                if (tel.isNotEmpty || vend.isNotEmpty) ...[
                  const SizedBox(height: 7),
                  Text(
                    [if (tel.isNotEmpty) 'Tel: $tel', if (vend.isNotEmpty) 'Vendedor: $vend'].join(' · '),
                    style: TextStyle(fontSize: 12, color: pal.gris),
                  ),
                ],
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
  String _modo = 'sin_ficha'; // 'sin_ficha' | 'con_ficha'
  String _tipoPersona = 'individual'; // 'individual' | 'business'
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

  // Ficha de crédito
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
    final esEmp = _tipoPersona == 'business';
    final conFicha = _modo == 'con_ficha';

    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(
        title: const Text('Nuevo cliente'),
        backgroundColor: pal.pantalla(pal.superficie),
        bottom: _guardando
            ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2))
            : null,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 32),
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
          const SizedBox(height: 6),
          Text(
            conFicha
                ? 'Crea el cliente junto con su ficha de crédito y, opcionalmente, sus PDFs y fotos del local.'
                : 'Alta rápida solo con datos básicos. Después puedes completar su ficha y fotos cuando quieras.',
            style: TextStyle(fontSize: 12.5, color: pal.gris),
          ),
          const SizedBox(height: 14),
          _seccion(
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
                      items: _prefijosDoc.map((p) => DropdownMenuItem(value: p, child: Text(p))).toList(),
                      onChanged: (v) { if (v != null) setState(() => _prefijoDoc = v); },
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
                Text('Referencias comerciales (mín. 1) *', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.tinta)),
                const SizedBox(height: 8),
                for (var i = 0; i < _refs.length; i++) _filaReferencia(_refs[i], i, _refs.length > 1, () {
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
                'Documentos PDF y fotos del local (opcional)',
                [
                  Text('Documentos (PDF)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.gris)),
                  const SizedBox(height: 6),
                  for (final e in widget.expedienteDocs.entries) _slotSelector(e.key, e.value, esPdf: true),
                  const SizedBox(height: 10),
                  Text('Fotos del local', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.gris)),
                  const SizedBox(height: 6),
                  for (final e in widget.expedienteFotos.entries) _slotSelector(e.key, e.value, esPdf: false),
                ],
              ),
            ],
          ],
          if (_error != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: pal.claro(const Color(0xFFFEE2E2)),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFFCA5A5)),
              ),
              child: Text(_error!, style: const TextStyle(color: _rojo, fontWeight: FontWeight.w700)),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton.icon(
            key: const ValueKey('nc_btn_guardar'),
            style: FilledButton.styleFrom(
              backgroundColor: _teal,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            onPressed: _guardando ? null : _guardar,
            icon: Icon(conFicha ? Icons.assignment_turned_in_rounded : Icons.person_add_rounded),
            label: Text(
              _guardando ? (_progreso ?? 'Guardando…') : (conFicha ? 'Crear cliente con ficha' : 'Crear cliente'),
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
            ),
          ),
        ],
      ),
    );
  }

  Widget _slotSelector(String slot, Map<String, dynamic> meta, {required bool esPdf}) {
    final titulo = aTexto(meta['titulo']).isNotEmpty ? aTexto(meta['titulo']) : slot;
    final elegido = _archivosElegidos[slot];
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: pal.superficie,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: elegido != null ? _verde : pal.claro(const Color(0xFFCBD5E1))),
      ),
      child: Row(
        children: [
          Icon(esPdf ? Icons.picture_as_pdf_rounded : Icons.photo_camera_outlined, color: elegido != null ? _verde : pal.gris, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(titulo, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.tinta)),
                Text(
                  elegido != null ? elegido.nombre : aTexto(meta['ayuda']),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: elegido != null ? _verde : pal.gris),
                ),
              ],
            ),
          ),
          if (elegido != null)
            IconButton(
              tooltip: 'Quitar',
              icon: const Icon(Icons.close_rounded, size: 18, color: _rojo),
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

  Widget _seccion(String titulo, List<Widget> hijos) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: pal.tarjeta,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: pal.claro(const Color(0xFFE2E8F0))),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(titulo, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.tinta)),
        const SizedBox(height: 12),
        ...hijos,
      ],
    ),
  );

  Widget _filaReferencia(_ReferenciaCtrl r, int idx, bool puedeBorrar, VoidCallback alBorrar) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: pal.superficie,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: pal.claro(const Color(0xFFCBD5E1))),
    ),
    child: Column(
      children: [
        Row(
          children: [
            Expanded(child: Text('Referencia #${idx + 1}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: pal.gris))),
            if (puedeBorrar)
              IconButton(
                tooltip: 'Quitar referencia',
                icon: const Icon(Icons.delete_outline_rounded, size: 18, color: _rojo),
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
/// Incluye las 6 pestañas: Resumen, Ficha crédito, Fotos / Exp, Facturas, Visitas
/// y Gestiones / Histórico. Teléfono en texto plano seleccionable (SIN botones
/// de Llamar ni WhatsApp).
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

  @override
  State<FichaMisClientesPantalla> createState() => _FichaMisClientesPantallaState();
}

class _FichaMisClientesPantallaState extends State<FichaMisClientesPantalla> {
  Map<String, dynamic>? _ficha;
  String? _error;
  bool _cargando = true;
  String _facFiltro = 'todas';

  // Ficha de crédito
  bool _fcInicializada = false;
  bool _fcGuardando = false;
  final _fcRazonCtrl = TextEditingController();
  final _fcDirCtrl = TextEditingController();
  final _fcTipoNegCtrl = TextEditingController();
  final _fcPuntoRefCtrl = TextEditingController();
  final _fcRifCtrl = TextEditingController();
  final _fcTel1Ctrl = TextEditingController();
  final _fcTel2Ctrl = TextEditingController();
  final _fcC1NomCtrl = TextEditingController();
  final _fcC1CarCtrl = TextEditingController();
  final _fcC2NomCtrl = TextEditingController();
  final _fcC2CarCtrl = TextEditingController();
  final _fcCotizCtrl = TextEditingController();
  final _fcDiasSolCtrl = TextEditingController();
  final _fcMontoSolCtrl = TextEditingController();
  final List<_ReferenciaCtrl> _fcRefs = [];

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

  @override
  void dispose() {
    for (final c in [
      _fcRazonCtrl,
      _fcDirCtrl,
      _fcTipoNegCtrl,
      _fcPuntoRefCtrl,
      _fcRifCtrl,
      _fcTel1Ctrl,
      _fcTel2Ctrl,
      _fcC1NomCtrl,
      _fcC1CarCtrl,
      _fcC2NomCtrl,
      _fcC2CarCtrl,
      _fcCotizCtrl,
      _fcDiasSolCtrl,
      _fcMontoSolCtrl,
    ]) {
      c.dispose();
    }
    for (final r in _fcRefs) {
      r.dispose();
    }
    super.dispose();
  }

  void _poblarFormFicha(Map<String, dynamic> ficha) {
    final fc = aMapa(ficha['ficha_credito']);
    final datos = aMapa(fc['datos']);
    final cli = aMapa(ficha['cliente']);

    _fcRazonCtrl.text = aTexto(datos['razon_social']).isNotEmpty ? aTexto(datos['razon_social']) : aTexto(cli['nombre']);
    _fcDirCtrl.text = aTexto(datos['direccion']).isNotEmpty ? aTexto(datos['direccion']) : aTexto(cli['direccion']);
    _fcTipoNegCtrl.text = aTexto(datos['tipo_negocio']);
    _fcPuntoRefCtrl.text = aTexto(datos['punto_referencia']);
    _fcRifCtrl.text = aTexto(datos['rif']).isNotEmpty ? aTexto(datos['rif']) : aTexto(cli['rif']);
    _fcTel1Ctrl.text = aTexto(datos['telefono_1']).isNotEmpty ? aTexto(datos['telefono_1']) : aTexto(cli['telefono']);
    _fcTel2Ctrl.text = aTexto(datos['telefono_2']);
    _fcC1NomCtrl.text = aTexto(datos['contacto_1_nombre']);
    _fcC1CarCtrl.text = aTexto(datos['contacto_1_cargo']);
    _fcC2NomCtrl.text = aTexto(datos['contacto_2_nombre']);
    _fcC2CarCtrl.text = aTexto(datos['contacto_2_cargo']);
    _fcCotizCtrl.text = aTexto(datos['numero_cotizacion']);
    _fcDiasSolCtrl.text = datos['dias_solicitados'] == null ? '' : '${aInt(datos['dias_solicitados'])}';
    _fcMontoSolCtrl.text = datos['monto_solicitado'] == null ? '' : '${datos['monto_solicitado']}';

    for (final r in _fcRefs) {
      r.dispose();
    }
    _fcRefs.clear();
    final refs = aListaDeMapas(datos['referencias_comerciales']);
    if (refs.isEmpty) {
      _fcRefs.add(_ReferenciaCtrl());
    } else {
      for (final ref in refs) {
        _fcRefs.add(_ReferenciaCtrl(ref));
      }
    }
    _fcInicializada = true;
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/mis-clientes/${widget.clienteId}/ficha'));
      if (!mounted) return;
      if (!_fcInicializada) _poblarFormFicha(r);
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

  Future<void> _guardarFichaCredito() async {
    if (_fcGuardando) return;
    setState(() => _fcGuardando = true);
    try {
      final payload = <String, dynamic>{
        'razon_social': _fcRazonCtrl.text.trim(),
        'direccion': _fcDirCtrl.text.trim(),
        'tipo_negocio': _fcTipoNegCtrl.text.trim(),
        'punto_referencia': _fcPuntoRefCtrl.text.trim(),
        'rif': _fcRifCtrl.text.trim(),
        'telefono_1': _fcTel1Ctrl.text.trim(),
        'telefono_2': _fcTel2Ctrl.text.trim(),
        'contacto_1_nombre': _fcC1NomCtrl.text.trim(),
        'contacto_1_cargo': _fcC1CarCtrl.text.trim(),
        'contacto_2_nombre': _fcC2NomCtrl.text.trim(),
        'contacto_2_cargo': _fcC2CarCtrl.text.trim(),
        'referencias_comerciales': _fcRefs.where((r) => r.esValida).map((r) => r.toJson()).toList(),
        'numero_cotizacion': _fcCotizCtrl.text.trim(),
        if (_fcDiasSolCtrl.text.trim().isNotEmpty) 'dias_solicitados': int.tryParse(_fcDiasSolCtrl.text.trim()),
        if (_fcMontoSolCtrl.text.trim().isNotEmpty) 'monto_solicitado': double.tryParse(_fcMontoSolCtrl.text.trim().replaceAll(',', '.')),
      };
      final r = exigirExito(await widget.api.postJson('/mi-panel/mis-clientes/${widget.clienteId}/ficha-credito', payload));
      if (!mounted) return;
      final fcActual = aMapa(_ficha?['ficha_credito']);
      setState(() {
        _fcGuardando = false;
        if (_ficha != null) {
          _ficha = {
            ..._ficha!,
            'ficha_credito': {
              ...fcActual,
              if (r['estado'] is Map) 'estado': aMapa(r['estado']),
              if (r['datos'] is Map) 'datos': aMapa(r['datos']),
            },
          };
        }
      });
      avisoCorto(context, aTexto(r['msg']).isNotEmpty ? aTexto(r['msg']) : 'Ficha de crédito guardada.');
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _fcGuardando = false);
      avisoCorto(context, e.mensaje, mal: true);
    }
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
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Quitar archivo'),
        content: Text('¿Quitar «$titulo» del expediente de este cliente?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _rojo),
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
      backgroundColor: pal.tarjeta,
      builder: (hoja) => StatefulBuilder(
        builder: (ctx, setH) => Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.viewInsetsOf(hoja).bottom + 16),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Registrar gestión', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.tinta)),
                const SizedBox(height: 12),
                ValueListenableBuilder<String>(
                  valueListenable: motivoCtrl,
                  builder: (_, val, __) => DropdownButtonFormField<String>(
                    initialValue: val,
                    decoration: const InputDecoration(labelText: 'Motivo *', border: OutlineInputBorder()),
                    items: widget.motivos.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value))).toList(),
                    onChanged: (v) { if (v != null) motivoCtrl.value = v; },
                  ),
                ),
                const SizedBox(height: 10),
                ValueListenableBuilder<String>(
                  valueListenable: resCtrl,
                  builder: (_, val, __) => DropdownButtonFormField<String>(
                    initialValue: val,
                    decoration: const InputDecoration(labelText: '¿Cómo salió? *', border: OutlineInputBorder()),
                    items: widget.resultados.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value))).toList(),
                    onChanged: (v) { if (v != null) resCtrl.value = v; },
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
                if (err != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(err!, style: const TextStyle(color: _rojo, fontWeight: FontWeight.w700))),
                const SizedBox(height: 12),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: _teal, padding: const EdgeInsets.symmetric(vertical: 12)),
                  onPressed: guardando
                      ? null
                      : () async {
                          setH(() { guardando = true; err = null; });
                          try {
                            await widget.api.postJson('/mi-panel/mis-clientes/${widget.clienteId}/gestion', {
                              'motivo': motivoCtrl.value,
                              'resultado': resCtrl.value,
                              'compromiso': compCtrl.text.trim(),
                              'observacion': obsCtrl.text.trim(),
                            });
                            if (hoja.mounted) Navigator.of(hoja).pop(true);
                          } on ApiError catch (e) {
                            setH(() { guardando = false; err = e.mensaje; });
                          }
                        },
                  child: Text(guardando ? 'Guardando…' : 'Guardar gestión', style: const TextStyle(fontWeight: FontWeight.w800)),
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
      backgroundColor: pal.tarjeta,
      builder: (hoja) => StatefulBuilder(
        builder: (ctx, setH) => Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.viewInsetsOf(hoja).bottom + 16),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(widget.motivoAnalisisNombre, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.tinta)),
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
                if (err != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(err!, style: const TextStyle(color: _rojo, fontWeight: FontWeight.w700))),
                const SizedBox(height: 12),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: _morado, padding: const EdgeInsets.symmetric(vertical: 12)),
                  onPressed: guardando
                      ? null
                      : () async {
                          setH(() { guardando = true; err = null; });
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
                            setH(() { guardando = false; err = e.mensaje; });
                          }
                        },
                  child: Text(guardando ? 'Guardando…' : 'Guardar análisis', style: const TextStyle(fontWeight: FontWeight.w800)),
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
          backgroundColor: pal.pantalla(pal.superficie),
          appBar: AppBar(
            title: Text(titulo),
            backgroundColor: pal.pantalla(pal.superficie),
            bottom: TabBar(
              isScrollable: true,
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
                        _tabResumen(_ficha!, tabContext),
                        _tabFichaCredito(_ficha!),
                        _tabExpediente(_ficha!),
                        _tabFacturas(_ficha!),
                        _tabVisitas(_ficha!),
                        _tabGestiones(_ficha!),
                      ],
                    ),
        ),
      ),
    );
  }

  Widget _tabResumen(Map<String, dynamic> d, BuildContext tabContext) {
    final c = aMapa(d['cliente']);
    final deuda = aNum(d['deuda']);
    final sinProc = aMapa(d['sin_procesar']);
    final uv = d['ultima_visita'] is Map ? aMapa(d['ultima_visita']) : null;
    final tel = aTexto(c['telefono']);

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
      padding: const EdgeInsets.all(14),
      children: [
        if (fcDisp || expDisp) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (fcDisp)
                fcComp
                    ? OutlinedButton.icon(
                        onPressed: () => DefaultTabController.of(tabContext).animateTo(1),
                        icon: const Icon(Icons.assignment_turned_in_rounded, size: 17, color: _verde),
                        label: Text('Ficha completa ($fcLlenos/$fcTotal)'),
                      )
                    : FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: _teal),
                        onPressed: () => DefaultTabController.of(tabContext).animateTo(1),
                        icon: const Icon(Icons.edit_note_rounded, size: 18),
                        label: Text(fcExiste ? 'Completar ficha ($fcLlenos/$fcTotal)' : 'Llenar ficha de crédito'),
                      ),
              if (expDisp)
                expComp
                    ? OutlinedButton.icon(
                        onPressed: () => DefaultTabController.of(tabContext).animateTo(2),
                        icon: const Icon(Icons.photo_library_outlined, size: 17, color: _verde),
                        label: Text('Fotos / Exp ($expListos/$expTotal)'),
                      )
                    : FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: _ambar),
                        onPressed: () => DefaultTabController.of(tabContext).animateTo(2),
                        icon: const Icon(Icons.add_a_photo_rounded, size: 17),
                        label: Text('Subir fotos/PDF ($expListos/$expTotal)'),
                      ),
            ],
          ),
          const SizedBox(height: 10),
        ],
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: pal.tarjeta,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: pal.claro(const Color(0xFFE2E8F0))),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (aTexto(c['empresa']).isNotEmpty) _dato('Empresa', aTexto(c['empresa'])),
              if (aTexto(c['rif']).isNotEmpty) _dato('RIF / Cédula', aTexto(c['rif'])),
              // Teléfono únicamente como texto plano seleccionable (sin Llamar ni WhatsApp)
              if (tel.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(width: 96, child: Text('Teléfono', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.gris))),
                      Expanded(child: SelectableText(tel, style: TextStyle(fontSize: 13.5, color: pal.tinta))),
                    ],
                  ),
                ),
              if (aTexto(c['correo']).isNotEmpty) _dato('Correo', aTexto(c['correo'])),
              if (aTexto(c['direccion']).isNotEmpty) _dato('Dirección', aTexto(c['direccion'])),
              _dato('Vendedor', aTexto(c['vendedor']).isNotEmpty ? aTexto(c['vendedor']) : 'Sin vendedor'),
              if (fcDisp)
                _dato(
                  'Ficha créd.',
                  fcComp ? 'Completa ($fcLlenos/$fcTotal)' : (fcExiste ? 'Incompleta ($fcLlenos/$fcTotal)' : 'Sin ficha'),
                ),
              if (expDisp)
                _dato(
                  'Fotos / Exp',
                  expComp ? 'Completo ($expListos/$expTotal)' : 'Faltan archivos ($expListos/$expTotal)',
                ),
              _dato(
                'Última visita',
                uv == null
                    ? 'Nunca visitado'
                    : '${aTexto(uv['fecha'])} · ${aTexto(uv['tipo'])}${uv['porcentaje'] != null ? ' (${aInt(uv['porcentaje'])}%)' : ''}',
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: deuda > 0.01 ? pal.claro(const Color(0xFFFEF2F2)) : pal.claro(const Color(0xFFF0FDF4)),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: deuda > 0.01 ? const Color(0xFFFECACA) : const Color(0xFFBBF7D0)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('DEUDA PENDIENTE', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: pal.gris)),
                    Text(_dinero(deuda, widget.moneda), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: deuda > 0.01 ? _rojo : _verde)),
                  ],
                ),
              ),
              if (d['dias_vencidos'] != null)
                Pastilla(
                  aInt(d['dias_vencidos']) > 0 ? '${aInt(d['dias_vencidos'])} d vencidos' : 'Al día',
                  fondo: aBool(d['hay_que_llamarlo']) ? const Color(0xFFFEE2E2) : (aInt(d['dias_vencidos']) > 0 ? const Color(0xFFFEF3C7) : const Color(0xFFDCFCE7)),
                  letra: aBool(d['hay_que_llamarlo']) ? _rojo : (aInt(d['dias_vencidos']) > 0 ? _ambar : _verde),
                ),
            ],
          ),
        ),
        if (aInt(sinProc['cantidad']) > 0) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: pal.claro(const Color(0xFFFEF3C7)),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFFDE68A)),
            ),
            child: Text(
              'Cobros sin procesar: ${aInt(sinProc['cantidad'])} por ${_dinero(sinProc['total'], widget.moneda)}. Aún no se descuentan de la deuda.',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(_ambar)),
            ),
          ),
        ],
      ],
    );
  }

  Widget _tabFichaCredito(Map<String, dynamic> d) {
    final fc = aMapa(d['ficha_credito']);
    final disponible = fc.containsKey('disponible') ? aBool(fc['disponible']) : true;
    if (!disponible) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('La ficha de crédito aún no está disponible.', style: TextStyle(color: pal.gris)),
        ),
      );
    }

    final est = aMapa(fc['estado']);
    final existe = aBool(est['existe']);
    final completa = aBool(est['completa']);
    final llenos = aInt(est['llenos']);
    final total = aInt(est['total']) > 0 ? aInt(est['total']) : 9;
    final faltan = [
      for (final x in (est['faltan'] is List ? est['faltan'] as List : const []))
        if (aTexto(x).isNotEmpty) aTexto(x),
    ];

    final Color bg;
    final Color fg;
    final String banner;
    if (completa) {
      bg = pal.claro(const Color(0xFFDCFCE7));
      fg = pal.oscuro(_verde);
      banner = 'Ficha de crédito completa ($llenos/$total).';
    } else if (existe) {
      bg = pal.claro(const Color(0xFFFEF3C7));
      fg = pal.oscuro(_ambar);
      banner = 'Ficha incompleta ($llenos/$total). Faltan: ${faltan.join(', ')}.';
    } else {
      bg = pal.claro(const Color(0xFFF1F5F9));
      fg = pal.tinta;
      banner = 'Sin ficha de crédito guardada todavía. Completa los campos obligatorios y guarda.';
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 32),
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: fg.withValues(alpha: 0.3)),
          ),
          child: Text(banner, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: fg)),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('fc_razon_social'),
          controller: _fcRazonCtrl,
          decoration: const InputDecoration(labelText: 'Razón social / comercio *', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const ValueKey('fc_direccion'),
          controller: _fcDirCtrl,
          maxLines: 2,
          decoration: const InputDecoration(labelText: 'Dirección *', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const ValueKey('fc_tipo_negocio'),
          controller: _fcTipoNegCtrl,
          decoration: const InputDecoration(labelText: 'Tipo de negocio *', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const ValueKey('fc_punto_referencia'),
          controller: _fcPuntoRefCtrl,
          decoration: const InputDecoration(labelText: 'Punto de referencia *', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('fc_rif'),
                controller: _fcRifCtrl,
                decoration: const InputDecoration(labelText: 'RIF *', border: OutlineInputBorder()),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                key: const ValueKey('fc_tel1'),
                controller: _fcTel1Ctrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Teléfono 1 *', border: OutlineInputBorder()),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _fcTel2Ctrl,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(labelText: 'Teléfono 2 (opcional)', border: OutlineInputBorder()),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('fc_c1_nombre'),
                controller: _fcC1NomCtrl,
                decoration: const InputDecoration(labelText: 'Contacto 1 nombre *', border: OutlineInputBorder()),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                key: const ValueKey('fc_c1_cargo'),
                controller: _fcC1CarCtrl,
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
                controller: _fcC2NomCtrl,
                decoration: const InputDecoration(labelText: 'Contacto 2 (opc.)', border: OutlineInputBorder()),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _fcC2CarCtrl,
                decoration: const InputDecoration(labelText: 'Cargo 2 (opc.)', border: OutlineInputBorder()),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text('Referencias comerciales (mín. 1) *', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.tinta)),
        const SizedBox(height: 8),
        for (var i = 0; i < _fcRefs.length; i++)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: pal.tarjeta,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: pal.claro(const Color(0xFFCBD5E1))),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(child: Text('Referencia #${i + 1}', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: pal.gris))),
                    if (_fcRefs.length > 1)
                      IconButton(
                        tooltip: 'Quitar referencia',
                        icon: const Icon(Icons.delete_outline_rounded, size: 18, color: _rojo),
                        onPressed: () => setState(() => _fcRefs.removeAt(i).dispose()),
                      ),
                  ],
                ),
                TextField(
                  key: ValueKey('fc_ref_marcas_$i'),
                  controller: _fcRefs[i].marcas,
                  decoration: const InputDecoration(labelText: 'Marcas *', isDense: true, border: OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                TextField(
                  key: ValueKey('fc_ref_dist_$i'),
                  controller: _fcRefs[i].distribuidor,
                  decoration: const InputDecoration(labelText: 'Distribuidor / Proveedor *', isDense: true, border: OutlineInputBorder()),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _fcRefs[i].telefono,
                        decoration: const InputDecoration(labelText: 'Teléfono', isDense: true, border: OutlineInputBorder()),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: TextField(
                        controller: _fcRefs[i].diasCredito,
                        decoration: const InputDecoration(labelText: 'Días créd.', isDense: true, border: OutlineInputBorder()),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: TextField(
                        controller: _fcRefs[i].promedioCompra,
                        decoration: const InputDecoration(labelText: 'Prom. compra', isDense: true, border: OutlineInputBorder()),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(() => _fcRefs.add(_ReferenciaCtrl())),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Agregar referencia'),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _fcCotizCtrl,
                decoration: const InputDecoration(labelText: 'Nro. cotización', border: OutlineInputBorder()),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _fcDiasSolCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Días solic.', border: OutlineInputBorder()),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _fcMontoSolCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Monto solic.', border: OutlineInputBorder()),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          key: const ValueKey('fc_btn_guardar'),
          style: FilledButton.styleFrom(backgroundColor: _teal, padding: const EdgeInsets.symmetric(vertical: 14)),
          onPressed: _fcGuardando ? null : _guardarFichaCredito,
          icon: const Icon(Icons.save_rounded),
          label: Text(_fcGuardando ? 'Guardando…' : 'Guardar ficha de crédito', style: const TextStyle(fontWeight: FontWeight.w800)),
        ),
      ],
    );
  }

  Widget _tabExpediente(Map<String, dynamic> d) {
    final exp = aMapa(d['expediente']);
    final disponible = exp.containsKey('disponible') ? aBool(exp['disponible']) : true;
    if (!disponible) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('El expediente de fotos y documentos aún no está disponible.', style: TextStyle(color: pal.gris)),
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
      bg = pal.claro(const Color(0xFFDCFCE7));
      fg = pal.oscuro(_verde);
      msg = 'Expediente completo ($listos/$total): Cédula, RIF y las 5 fotos del local cargados.';
    } else if (listos == 0) {
      bg = pal.claro(const Color(0xFFFEE2E2));
      fg = pal.oscuro(_rojo);
      msg = 'Sin documentos ni fotos cargados (0/$total). Sube Cédula, RIF (PDF) y las 5 fotos del local.';
    } else {
      bg = pal.claro(const Color(0xFFFEF3C7));
      fg = pal.oscuro(_ambar);
      msg = 'Expediente incompleto ($listos/$total). Faltan: ${faltan.join(', ')}.';
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 32),
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: fg.withValues(alpha: 0.3)),
          ),
          child: Text(msg, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: fg)),
        ),
        const SizedBox(height: 14),
        Text('1. Documentos del cliente (PDF)', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.gris)),
        const SizedBox(height: 8),
        for (final e in docsSlots.entries)
          _tarjetaSlotExpediente(
            e.key,
            e.value,
            archivos[e.key] is Map ? aMapa(archivos[e.key]) : null,
            esPdf: true,
          ),
        const SizedBox(height: 14),
        Text('2. Fotos de referencia del local (5 obligatorias)', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.gris)),
        const SizedBox(height: 8),
        for (final e in fotosSlots.entries)
          _tarjetaSlotExpediente(
            e.key,
            e.value,
            archivos[e.key] is Map ? aMapa(archivos[e.key]) : null,
            esPdf: false,
          ),
      ],
    );
  }

  Widget _tarjetaSlotExpediente(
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
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: archivo != null ? _verde : (obligatorio ? _ambar : pal.claro(const Color(0xFFE2E8F0)))),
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
                    Text(titulo, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
                    if (ayuda.isNotEmpty)
                      Text(ayuda, style: TextStyle(fontSize: 12, color: pal.gris)),
                  ],
                ),
              ),
              Pastilla(
                archivo != null ? 'Listo' : (obligatorio ? 'Falta' : 'Opcional'),
                fondo: archivo != null ? const Color(0xFFDCFCE7) : (obligatorio ? const Color(0xFFFEF3C7) : const Color(0xFFF1F5F9)),
                letra: archivo != null ? _verde : (obligatorio ? _ambar : const Color(0xFF475569)),
              ),
            ],
          ),
          if (!esPdf && url.isNotEmpty) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.network(
                url,
                height: 120,
                width: double.infinity,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => Container(
                  height: 70,
                  color: pal.superficie,
                  alignment: Alignment.center,
                  child: Text('Vista previa no disponible', style: TextStyle(fontSize: 12, color: pal.gris)),
                ),
              ),
            ),
          ],
          if (info.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(info, style: TextStyle(fontSize: 11.5, color: pal.gris)),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (url.isNotEmpty)
                OutlinedButton.icon(
                  onPressed: () => abrirEnlace(context, url),
                  icon: Icon(esPdf ? Icons.picture_as_pdf_rounded : Icons.open_in_new_rounded, size: 17),
                  label: const Text('Ver'),
                ),
              FilledButton.icon(
                key: ValueKey('mc_exp_subir_$slot'),
                style: FilledButton.styleFrom(backgroundColor: archivo != null ? _azul : _teal),
                onPressed: ocupado ? null : () => _subirSlotExpediente(slot, esPdf: esPdf, titulo: titulo),
                icon: ocupado
                    ? const SizedBox(width: 15, height: 15, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : Icon(esPdf ? Icons.upload_file_rounded : Icons.add_a_photo_rounded, size: 17),
                label: Text(ocupado ? 'Subiendo…' : (archivo != null ? 'Reemplazar' : (esPdf ? 'Elegir PDF' : 'Subir foto'))),
              ),
              if (archivo != null)
                OutlinedButton.icon(
                  key: ValueKey('mc_exp_quitar_$slot'),
                  style: OutlinedButton.styleFrom(foregroundColor: _rojo),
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

  Widget _dato(String k, String v) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(width: 96, child: Text(k, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.gris))),
        Expanded(child: Text(v, style: TextStyle(fontSize: 13.5, color: pal.tinta))),
      ],
    ),
  );

  Widget _tabFacturas(Map<String, dynamic> d) {
    final pend = aListaDeMapas(d['facturas']);
    final pag = aListaDeMapas(d['facturas_pagadas']);
    final lista = switch (_facFiltro) {
      'vencida' => pend.where((f) => aTexto(f['estado']) == 'vencida').toList(),
      'vigente' => pend.where((f) => aTexto(f['estado']) == 'vigente').toList(),
      'pagada' => pag,
      _ => [...pend, ...pag],
    };

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (k, lbl) in [
              ('todas', 'Todas (${pend.length + pag.length})'),
              ('vencida', 'Vencidas'),
              ('vigente', 'Vigentes'),
              ('pagada', 'Pagadas (${pag.length})'),
            ])
              ChoiceChip(
                label: Text(lbl),
                selected: _facFiltro == k,
                onSelected: (_) => setState(() => _facFiltro = k),
              ),
          ],
        ),
        const SizedBox(height: 10),
        if (lista.isEmpty)
          Text('Sin facturas para este filtro.', style: TextStyle(color: pal.gris))
        else
          ...lista.map((f) {
            final est = aTexto(f['estado']);
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: pal.tarjeta,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: pal.claro(const Color(0xFFE2E8F0))),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(aTexto(f['numero']).isNotEmpty ? aTexto(f['numero']) : aTexto(f['invoice_no']), style: TextStyle(fontWeight: FontWeight.w800, color: pal.tinta))),
                      Text(_dinero(f.containsKey('saldo') ? f['saldo'] : f['total'], widget.moneda), style: TextStyle(fontWeight: FontWeight.w800, color: pal.tinta)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text('${aTexto(f['fecha'])}${aTexto(f['vence']).isNotEmpty ? ' · Vence ${aTexto(f['vence'])}' : ''}', style: TextStyle(fontSize: 12, color: pal.gris)),
                  const SizedBox(height: 6),
                  Pastilla(
                    est == 'vencida' ? 'Vencida ${aInt(f['dias_vencidos'])} d' : (est == 'vigente' ? 'Vigente' : 'Pagada'),
                    fondo: est == 'vencida' ? const Color(0xFFFEE2E2) : (est == 'vigente' ? const Color(0xFFFEF3C7) : const Color(0xFFDCFCE7)),
                    letra: est == 'vencida' ? _rojo : (est == 'vigente' ? _ambar : _verde),
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }

  Widget _tabVisitas(Map<String, dynamic> d) {
    final visitas = aListaDeMapas(d['visitas']);
    if (visitas.isEmpty) {
      return Center(child: Text('No hay visitas registradas para este cliente.', style: TextStyle(color: pal.gris)));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(14),
      itemCount: visitas.length,
      itemBuilder: (_, i) {
        final v = visitas[i];
        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: pal.tarjeta,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: pal.claro(const Color(0xFFE2E8F0))),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text('${aTexto(v['fecha'])} · ${aTexto(v['tipo'])}', style: TextStyle(fontWeight: FontWeight.w800, color: pal.tinta))),
                  if (v['porcentaje'] != null)
                    Pastilla('${aInt(v['porcentaje'])}%', fondo: const Color(0xFFDBEAFE), letra: _azul)
                  else
                    Pastilla(aTexto(v['resultado']), fondo: const Color(0xFFF1F5F9), letra: const Color(0xFF475569)),
                ],
              ),
              if (aTexto(v['quien']).isNotEmpty)
                Padding(padding: const EdgeInsets.only(top: 3), child: Text('Por: ${aTexto(v['quien'])}', style: TextStyle(fontSize: 12, color: pal.gris))),
              if (aTexto(v['observacion']).isNotEmpty)
                Padding(padding: const EdgeInsets.only(top: 4), child: Text(aTexto(v['observacion']), style: TextStyle(fontSize: 13, color: pal.tinta))),
            ],
          ),
        );
      },
    );
  }

  Widget _tabGestiones(Map<String, dynamic> d) {
    final puedeGestionar = aBool(d['puede_gestionar']);
    final gestiones = aListaDeMapas(d['gestiones']);

    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        if (puedeGestionar) ...[
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  key: const ValueKey('mc_btn_gestion'),
                  style: FilledButton.styleFrom(backgroundColor: _teal),
                  onPressed: _abrirFormGestion,
                  child: const Text('Registrar gestión'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  key: const ValueKey('mc_btn_analisis'),
                  style: FilledButton.styleFrom(backgroundColor: _morado),
                  onPressed: _abrirFormAnalisis,
                  child: const Text('Análisis de CxC'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        Text('Gestiones y análisis (${gestiones.length})', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
        const SizedBox(height: 8),
        if (gestiones.isEmpty)
          Text('Sin gestiones registradas.', style: TextStyle(color: pal.gris))
        else
          ...gestiones.map((g) {
            final esAn = aBool(g['es_analisis']);
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: esAn ? pal.claro(const Color(0xFFFAF5FF)) : pal.tarjeta,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: esAn ? const Color(0xFFD8B4FE) : pal.claro(const Color(0xFFE2E8F0))),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    esAn ? aTexto(g['motivo_nombre']) : '${aTexto(g['motivo_nombre'])} · ${aTexto(g['resultado_nombre'])}',
                    style: TextStyle(fontWeight: FontWeight.w800, color: pal.tinta),
                  ),
                  Text('${aTexto(g['fecha'])} · ${aTexto(g['quien'])}', style: TextStyle(fontSize: 12, color: pal.gris)),
                  if (esAn && aTexto(g['obs_vendedor']).isNotEmpty)
                    Padding(padding: const EdgeInsets.only(top: 4), child: Text('Vendedor: ${aTexto(g['obs_vendedor'])}', style: TextStyle(fontSize: 13, color: pal.tinta))),
                  if (esAn && aTexto(g['obs_direccion']).isNotEmpty)
                    Padding(padding: const EdgeInsets.only(top: 4), child: Text('Dirección: ${aTexto(g['obs_direccion'])}', style: TextStyle(fontSize: 13, color: pal.tinta))),
                  if (!esAn && aTexto(g['observacion']).isNotEmpty)
                    Padding(padding: const EdgeInsets.only(top: 4), child: Text(aTexto(g['observacion']), style: TextStyle(fontSize: 13, color: pal.tinta))),
                ],
              ),
            );
          }),
        const SizedBox(height: 16),
        Text('Histórico del cliente', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: _rojo),
                onPressed: () => _descargarYAbrir(
                  context,
                  widget.api,
                  Uri.parse('$apiBase/mi-panel/mis-clientes/${widget.clienteId}/historico/exportar/pdf'),
                  'historico_${widget.clienteId}.pdf',
                  excel: false,
                  custom: widget.exportarArchivo,
                ),
                icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
                label: const Text('Histórico PDF'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: _verde),
                onPressed: () => _descargarYAbrir(
                  context,
                  widget.api,
                  Uri.parse('$apiBase/mi-panel/mis-clientes/${widget.clienteId}/historico/exportar/excel'),
                  'historico_${widget.clienteId}.xlsx',
                  excel: true,
                  custom: widget.exportarArchivo,
                ),
                icon: const Icon(Icons.table_chart_outlined, size: 18),
                label: const Text('Histórico Excel'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (!_histCargado)
          OutlinedButton(onPressed: () => _cargarHistorico(), child: const Text('Cargar histórico'))
        else if (_histEventos.isEmpty)
          Text('Sin movimientos registrados.', style: TextStyle(color: pal.gris))
        else ...[
          ..._histEventos.map((e) => Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: pal.tarjeta,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: pal.claro(const Color(0xFFE2E8F0))),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(aTexto(e['titulo']), style: TextStyle(fontWeight: FontWeight.w700, color: pal.tinta))),
                        if (e['monto'] != null) Text(_dinero(e['monto'], widget.moneda), style: TextStyle(fontWeight: FontWeight.w700, color: pal.tinta)),
                      ],
                    ),
                    Text('${aTexto(e['fecha'])}${aTexto(e['usuario']).isNotEmpty ? ' · ${aTexto(e['usuario'])}' : ''}', style: TextStyle(fontSize: 11.5, color: pal.gris)),
                    if (aTexto(e['detalle']).isNotEmpty) Text(aTexto(e['detalle']), style: TextStyle(fontSize: 12.5, color: pal.tinta)),
                  ],
                ),
              )),
          if (_histHayMas)
            OutlinedButton(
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
