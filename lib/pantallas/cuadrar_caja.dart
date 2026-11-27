import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../api/api.dart';
import '../modelos/fichas.dart' show urlDelSitio;
import '../modelos/mensaje.dart' show formatoMonto;
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart' show abrirEnlace;
import '../ui/apariencia.dart';
import '../ui/camara.dart' show pedirFoto;
import '../ui/ficha_comun.dart' show CargandoFicha, FotoDeRed, avisoCorto;
import '../ui/galeria_soportes.dart' show esPdf;
import 'visor_imagenes.dart';

/// Archivo elegido desde cámara, galería o selector de PDF para los soportes de un cierre.
typedef ArchivoSoporteLocal = ({File archivo, String nombre, String? tipo});

/// Hook para pruebas: sustituye el selector nativo de archivos al subir soportes en «Cuadrar caja».
@visibleForTesting
Future<List<ArchivoSoporteLocal>> Function(String campo, int disponibles)? elegirSoportesCuadreDePrueba;

/// Abre el flujo nativo «Cuadrar caja» para corregir pagos y soportes de un cierre devuelto.
/// Devuelve el mensaje del servidor si se volvió a cerrar la caja, o `null` si se salió sin cerrar.
Future<String?> abrirCuadrarCaja(BuildContext context, {required Api api, required int cierreId}) {
  return Navigator.of(context).push<String>(
    MaterialPageRoute<String>(builder: (_) => CuadrarCajaPantalla(api: api, cierreId: cierreId)),
  );
}

String _normClaveCuadre(String campo) => campo.replaceFirstMapped(RegExp(r'\.(\d+)$'), (m) => '][${m.group(1)}');

/// Nombre del campo multipart que espera `CajaTiendaCuadrarController::cerrar`.
String campoArchivoCuadre(int cajaId, String campo, bool multiple) {
  final norm = _normClaveCuadre(campo);
  return 'cajas[$cajaId][$norm]${multiple ? '[]' : ''}';
}

/// Clave de campo con índice explícito para enviar múltiples elementos `quitar_*` en `Map<String, String>`.
String campoQuitarCuadre(int cajaId, String quitar, int indice) {
  final norm = _normClaveCuadre(quitar);
  return 'cajas[$cajaId][$norm][$indice]';
}

String? _mimeDeNombre(String nombre) {
  final low = nombre.toLowerCase();
  if (low.endsWith('.pdf')) return 'application/pdf';
  if (low.endsWith('.png')) return 'image/png';
  if (low.endsWith('.webp')) return 'image/webp';
  if (low.endsWith('.jpg') || low.endsWith('.jpeg')) return 'image/jpeg';
  return null;
}

/// Hoja modal compartida por «Cuadrar caja» y «Cerrar mi caja» para adjuntar foto o PDF hasta [disponibles].
Future<List<ArchivoSoporteLocal>> elegirArchivosSoporteModal(
  BuildContext context, {
  required int disponibles,
  bool permitirMultiple = true,
}) async {
  if (disponibles <= 0) {
    avisoCorto(context, 'Ya alcanzaste el máximo de archivos para este soporte.', mal: true);
    return const [];
  }
  final opcion = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    backgroundColor: pal.tarjeta,
    builder: (hoja) => SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: Icon(Icons.photo_camera_outlined, color: pal.tinta),
            title: Text('Tomar foto', style: TextStyle(color: pal.tinta, fontWeight: FontWeight.w600)),
            onTap: () => Navigator.of(hoja).pop('camara'),
          ),
          ListTile(
            leading: Icon(Icons.photo_library_outlined, color: pal.tinta),
            title: Text(permitirMultiple && disponibles > 1 ? 'Elegir fotos de galería' : 'Elegir foto de galería',
                style: TextStyle(color: pal.tinta, fontWeight: FontWeight.w600)),
            onTap: () => Navigator.of(hoja).pop('galeria'),
          ),
          ListTile(
            leading: Icon(Icons.picture_as_pdf_outlined, color: pal.tinta),
            title: Text('Elegir PDF o imagen', style: TextStyle(color: pal.tinta, fontWeight: FontWeight.w600)),
            onTap: () => Navigator.of(hoja).pop('archivo'),
          ),
        ],
      ),
    ),
  );
  if (opcion == null || !context.mounted) return const [];

  try {
    if (opcion == 'camara') {
      final x = await pedirFoto(context, ImageSource.camera, lado: 1600, calidad: 82);
      if (x == null) return const [];
      final nombre = x.name.isNotEmpty ? x.name : 'soporte_${DateTime.now().millisecondsSinceEpoch}.jpg';
      return [(archivo: File(x.path), nombre: nombre, tipo: _mimeDeNombre(nombre) ?? 'image/jpeg')];
    }
    if (opcion == 'galeria') {
      if (permitirMultiple && disponibles > 1) {
        final xs = await ImagePicker().pickMultiImage(maxWidth: 1600, maxHeight: 1600, imageQuality: 82);
        return [
          for (final x in xs.take(disponibles))
            (
              archivo: File(x.path),
              nombre: x.name.isNotEmpty ? x.name : 'foto_${DateTime.now().millisecondsSinceEpoch}.jpg',
              tipo: _mimeDeNombre(x.name) ?? 'image/jpeg',
            ),
        ];
      }
      final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, maxHeight: 1600, imageQuality: 82);
      if (x == null) return const [];
      final nombre = x.name.isNotEmpty ? x.name : 'foto_${DateTime.now().millisecondsSinceEpoch}.jpg';
      return [(archivo: File(x.path), nombre: nombre, tipo: _mimeDeNombre(nombre) ?? 'image/jpeg')];
    }
    final res = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['jpg', 'jpeg', 'png', 'webp', 'pdf'],
      allowMultiple: permitirMultiple && disponibles > 1,
    );
    return [
      for (final f in (res?.files ?? const <PlatformFile>[]).take(disponibles))
        if (f.path case final p?)
          (
            archivo: File(p),
            nombre: f.name.isNotEmpty ? f.name : p.split(Platform.pathSeparator).last,
            tipo: _mimeDeNombre(f.name.isNotEmpty ? f.name : p),
          ),
    ];
  } on PlatformException {
    if (context.mounted) avisoCorto(context, 'No se pudo abrir el selector de archivos.', mal: true);
    return const [];
  }
}

const _naranja = Color(0xFFEA580C);
const _rojo = Color(0xFFDC2626);
const _verde = Color(0xFF15803D);
const _ambar = Color(0xFFB45309);

class CuadrarCajaPantalla extends StatefulWidget {
  const CuadrarCajaPantalla({super.key, required this.api, required this.cierreId});

  final Api api;
  final int cierreId;

  @override
  State<CuadrarCajaPantalla> createState() => _CuadrarCajaPantallaState();
}

class _CuadrarCajaPantallaState extends State<CuadrarCajaPantalla> {
  Map<String, dynamic>? _datos;
  String? _error;
  bool _cargando = true;
  bool _enviando = false;
  final _buscar = TextEditingController();
  final Map<String, List<ArchivoSoporteLocal>> _archivos = {};
  final Set<String> _quitar = {};

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _buscar.dispose();
    super.dispose();
  }

  Future<void> _cargar({bool recargar = false}) async {
    if (!recargar) {
      setState(() {
        _cargando = true;
        _error = null;
      });
    } else {
      setState(() => _cargando = true);
    }
    try {
      final d = exigirExito(await widget.api.get('/caja-tienda/cierres/${widget.cierreId}/cuadrar/datos'));
      if (!mounted) return;
      if (!recargar) {
        _archivos.clear();
        _quitar.clear();
        for (final c in aListaDeMapas(d['cajas'])) {
          final cid = aInt(c['id']);
          for (final s in aListaDeMapas(c['soportes'])) {
            if (!aBool(s['multiple'])) continue;
            final quitar = aTexto(s['quitar']);
            for (final a in aListaDeMapas(s['archivos'])) {
              if (aBool(a['rechazado'])) {
                _quitar.add('$cid|$quitar|${aTexto(a['nombre'])}');
              }
            }
          }
        }
      }
      setState(() {
        _datos = d;
        _cargando = false;
        _error = null;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      if (recargar) {
        setState(() => _cargando = false);
        avisoCorto(context, e.sinRed ? 'Sin conexión.' : e.mensaje, mal: true);
      } else {
        setState(() {
          _cargando = false;
          _error = e.sinRed ? 'Sin conexión. Revisa tu internet.' : e.mensaje;
        });
      }
    }
  }

  Future<void> _editarVenta(int ventaId) async {
    final guardo = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => _EditarVentaCuadrePantalla(
          api: widget.api,
          cierreId: widget.cierreId,
          ventaId: ventaId,
        ),
      ),
    );
    if (guardo == true && mounted) {
      await _cargar(recargar: true);
    }
  }

  String _urlSoporte(String raw) {
    final r = raw.trim();
    if (r.isEmpty) return '';
    if (r.startsWith('http://') || r.startsWith('https://')) return r;
    return urlDelSitio(r);
  }

  void _abrirExistente(Map<String, dynamic> a, String titulo) {
    final url = _urlSoporte(aTexto(a['url']));
    if (url.isEmpty) return;
    if (aBool(a['pdf']) || esPdf(url)) {
      abrirEnlace(context, url);
    } else {
      verImagenes(context, [NetworkImage(url)], titulo: titulo);
    }
  }

  Future<void> _subirSoporte(int cajaId, Map<String, dynamic> s) async {
    final campo = aTexto(s['campo']);
    final multiple = aBool(s['multiple']);
    final max = aInt(s['maximo']) > 0 ? aInt(s['maximo']) : 5;
    final inpName = campoArchivoCuadre(cajaId, campo, multiple);
    final actuales = _archivos[inpName] ?? const <ArchivoSoporteLocal>[];
    final disponibles = multiple ? (max - actuales.length).clamp(0, max) : 1;
    if (multiple && disponibles <= 0) {
      avisoCorto(context, 'Máximo $max comprobantes en ${aTexto(s['etiqueta'])}.', mal: true);
      return;
    }
    final List<ArchivoSoporteLocal> elegidos;
    if (elegirSoportesCuadreDePrueba != null) {
      elegidos = await elegirSoportesCuadreDePrueba!(inpName, disponibles);
    } else {
      elegidos = await elegirArchivosSoporteModal(context, disponibles: disponibles, permitirMultiple: multiple);
    }
    if (!mounted || elegidos.isEmpty) return;
    setState(() {
      if (multiple) {
        final comb = [...actuales, ...elegidos];
        _archivos[inpName] = comb.length > max ? comb.sublist(0, max) : comb;
      } else {
        _archivos[inpName] = [elegidos.first];
      }
    });
  }

  Future<void> _cerrarCajaCorregida() async {
    final d = _datos;
    if (d == null || _enviando) return;
    final cajas = aListaDeMapas(d['cajas']);

    for (final c in cajas) {
      final cid = aInt(c['id']);
      for (final s in aListaDeMapas(c['soportes'])) {
        final multiple = aBool(s['multiple']);
        final campo = aTexto(s['campo']);
        final quitar = aTexto(s['quitar']);
        final etiqueta = aTexto(s['etiqueta']);
        final inpName = campoArchivoCuadre(cid, campo, multiple);
        final nuevos = (_archivos[inpName] ?? const []).length;
        final archivosExistentes = aListaDeMapas(s['archivos']);
        var quedan = 0;
        for (final a in archivosExistentes) {
          final qKey = '$cid|$quitar|${aTexto(a['nombre'])}';
          final quitado = _quitar.contains(qKey);
          if (aBool(a['rechazado']) && !quitado && nuevos == 0) {
            avisoCorto(context, 'Quita el comprobante rechazado de $etiqueta y sube otro.', mal: true);
            return;
          }
          if (!quitado) quedan++;
        }
        final total = quedan + nuevos;
        final max = aInt(s['maximo']) > 0 ? aInt(s['maximo']) : 5;
        if (aBool(s['hace_falta']) && total == 0) {
          avisoCorto(context, 'Falta el comprobante de $etiqueta.', mal: true);
          return;
        }
        if (total > max) {
          avisoCorto(context, 'Máximo $max comprobantes en $etiqueta.', mal: true);
          return;
        }
      }
    }

    final campos = <String, String>{};
    final archivos = <({String campo, File archivo, String nombre, String? tipo})>[];
    for (final c in cajas) {
      final cid = aInt(c['id']);
      for (final s in aListaDeMapas(c['soportes'])) {
        final multiple = aBool(s['multiple']);
        final campo = aTexto(s['campo']);
        final quitar = aTexto(s['quitar']);
        final inpName = campoArchivoCuadre(cid, campo, multiple);
        for (final f in _archivos[inpName] ?? const <ArchivoSoporteLocal>[]) {
          archivos.add((campo: inpName, archivo: f.archivo, nombre: f.nombre, tipo: f.tipo));
        }
        var qIdx = 0;
        for (final a in aListaDeMapas(s['archivos'])) {
          final nombre = aTexto(a['nombre']);
          if (_quitar.contains('$cid|$quitar|$nombre')) {
            campos[campoQuitarCuadre(cid, quitar, qIdx++)] = nombre;
          }
        }
      }
    }

    setState(() => _enviando = true);
    try {
      final r = exigirExito(await widget.api.enviarConArchivos(
        '/caja-tienda/cierres/${widget.cierreId}/cuadrar/cerrar',
        campos: campos,
        archivos: archivos,
      ));
      if (!mounted) return;
      final msg = aTexto(r['msg']).trim().isNotEmpty
          ? aTexto(r['msg']).trim()
          : 'Cierre #${widget.cierreId} cerrado otra vez y enviado a «por recibir».';
      Navigator.of(context).pop(msg);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _enviando = false);
      avisoCorto(context, e.sinRed ? 'Sin conexión. Inténtalo de nuevo.' : e.mensaje, mal: true);
      await _cargar(recargar: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _datos;
    final cInfo = aMapa(d?['cierre']);
    final dev = aMapa(d?['devolucion']);
    final ventas = aListaDeMapas(d?['ventas']);
    final cajas = aListaDeMapas(d?['cajas']);

    final q = _buscar.text.trim().toLowerCase();
    final ventasVis = q.isEmpty
        ? ventas
        : ventas.where((v) {
            final hay = '${aTexto(v['factura'])} ${aTexto(v['cliente'])} ${aTexto(v['tienda'])}'.toLowerCase();
            return hay.contains(q);
          }).toList();

    var difTotal = 0.0;
    for (final c in cajas) {
      final difCol = aListaDeMapas(c['columnas']).where((k) => aTexto(k['clave']) == 'diferencia').firstOrNull;
      if (difCol != null) difTotal += aNum(difCol['ahora']);
    }
    final difColor = difTotal > -0.05 ? _verde : (difTotal < -1.5 ? _rojo : _ambar);

    final sub = [
      aTexto(cInfo['tiendas']),
      if (aTexto(cInfo['fecha']).isNotEmpty) aTexto(cInfo['fecha']),
    ].where((x) => x.isNotEmpty).join(' · ');

    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(
        backgroundColor: pal.fondo,
        surfaceTintColor: Colors.transparent,
        foregroundColor: pal.tinta,
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('🔧 Cuadrar caja #${widget.cierreId}', style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800)),
            if (sub.isNotEmpty) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: pal.gris)),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Actualizar',
            onPressed: _cargando ? null : () => _cargar(recargar: _datos != null),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: d == null
          ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)
          : RefreshIndicator(
              onRefresh: () => _cargar(recargar: true),
              child: ListView(
                padding: EdgeInsets.fromLTRB(14, 10, 14, 24 + MediaQuery.paddingOf(context).bottom),
                children: [
                  if (_cargando) const Padding(padding: EdgeInsets.only(bottom: 8), child: LinearProgressIndicator(minHeight: 2)),
                  if (aTexto(dev['observacion']).isNotEmpty || (dev['items'] is List && (dev['items'] as List).isNotEmpty))
                    _tarjetaDevolucion(dev),
                  _tituloSeccion('1. Ventas del cierre (${ventas.length})', 'Toca una venta para editar sus pagos'),
                  const SizedBox(height: 6),
                  TextField(
                    key: const ValueKey('cuadre_buscar_venta'),
                    controller: _buscar,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: 'Buscar por # factura o cliente…',
                      prefixIcon: const Icon(Icons.search_rounded),
                      isDense: true,
                      filled: true,
                      fillColor: pal.tarjeta,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (ventasVis.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
                      alignment: Alignment.center,
                      child: Text('Ninguna venta coincide.', style: TextStyle(color: pal.gris)),
                    )
                  else
                    for (final v in ventasVis) _tarjetaVenta(v, variasCajas: cajas.length > 1),
                  const SizedBox(height: 8),
                  _tituloSeccion('2. Cómo queda la caja y sus soportes', null),
                  const SizedBox(height: 6),
                  for (final c in cajas) _tarjetaCaja(c),
                ],
              ),
            ),
      bottomNavigationBar: d == null
          ? null
          : SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                decoration: BoxDecoration(
                  color: pal.fondo,
                  border: Border(top: BorderSide(color: pal.borde)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Diferencia actual', style: TextStyle(fontSize: 11.5, color: pal.gris)),
                          Text(
                            '\$ ${formatoMonto(difTotal)}',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: pal.oscuro(difColor),
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    FilledButton(
                      key: const ValueKey('btn_cerrar_caja_corregida'),
                      onPressed: _enviando ? null : _cerrarCajaCorregida,
                      style: FilledButton.styleFrom(
                        backgroundColor: _naranja,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(0, 44),
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      child: Text(_enviando ? 'Cerrando caja…' : '✓ Cerrar caja corregida', style: const TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _tituloSeccion(String titulo, String? sub) => Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Flexible(
            child: Text(
              titulo.toUpperCase(),
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: pal.gris, letterSpacing: 0.4),
            ),
          ),
          if (sub != null) ...[
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                sub,
                textAlign: TextAlign.end,
                style: TextStyle(fontSize: 11, color: pal.gris2),
              ),
            ),
          ],
        ],
      );

  Widget _tarjetaDevolucion(Map<String, dynamic> dev) {
    final por = aTexto(dev['por']);
    final obs = aTexto(dev['observacion']);
    final items = dev['items'] is List ? (dev['items'] as List).map(aTexto).where((x) => x.isNotEmpty).toList() : const <String>[];
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: pal.claro(const Color(0xFFFFF7ED)),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: pal.claro(const Color(0xFFFDBA74))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '↩️ Qué devolvió Administración${por.isEmpty ? '' : ' ($por)'}',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFFC2410C))),
          ),
          if (obs.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text('«$obs»', style: TextStyle(fontSize: 13, color: pal.oscuro(const Color(0xFF7C2D12)))),
            ),
          for (final item in items)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text('• $item', style: TextStyle(fontSize: 12.5, color: pal.oscuro(const Color(0xFF9A3412)))),
            ),
        ],
      ),
    );
  }

  Widget _tarjetaVenta(Map<String, dynamic> v, {required bool variasCajas}) {
    final id = aInt(v['id']);
    final pagos = aListaDeMapas(v['pagos']);
    return Container(
      key: ValueKey('cuadre_venta_$id'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: pal.borde),
      ),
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
                    Text(aTexto(v['factura']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
                    const SizedBox(height: 2),
                    Text(
                      '${aTexto(v['hora'])} · ${aTexto(v['cliente']).isEmpty ? 'Sin cliente' : aTexto(v['cliente'])}',
                      style: TextStyle(fontSize: 12, color: pal.gris),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '\$ ${formatoMonto(aNum(v['total']))}',
                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()]),
                  ),
                  if (variasCajas && aTexto(v['tienda']).isNotEmpty)
                    Text(aTexto(v['tienda']), style: TextStyle(fontSize: 11, color: pal.gris)),
                ],
              ),
            ],
          ),
          if (pagos.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final p in pagos)
                  Opacity(
                    opacity: aBool(p['otro_cierre']) ? 0.55 : 1,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: pal.superficie,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: pal.borde),
                      ),
                      child: Text(
                        '${aTexto(p['metodo'])} \$ ${formatoMonto(aNum(p['usd']))}${p['bs'] != null ? ' · Bs ${formatoMonto(aNum(p['bs']))}' : ''}',
                        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: pal.tinta2, fontFeatures: const [FontFeature.tabularFigures()]),
                      ),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 9),
          OutlinedButton(
            key: ValueKey('btn_editar_venta_$id'),
            onPressed: () => _editarVenta(id),
            style: OutlinedButton.styleFrom(
              foregroundColor: pal.tinta,
              side: BorderSide(color: pal.borde),
              minimumSize: const Size(0, 38),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
            ),
            child: const Text('✏️ Editar pagos de esta venta', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  Widget _tarjetaCaja(Map<String, dynamic> c) {
    final cid = aInt(c['id']);
    final devuelta = aBool(c['devuelta']);
    final numero = aInt(c['numero']);
    final cols = aListaDeMapas(c['columnas']).where((k) {
      final clave = aTexto(k['clave']);
      return clave == 'monto_operaciones' || clave == 'total_calculado' || clave == 'diferencia' || aNum(k['antes']) != 0 || aNum(k['ahora']) != 0;
    }).toList();
    final sops = aListaDeMapas(c['soportes']);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: pal.borde),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${aTexto(c['tienda'])}${numero > 1 ? ' · $numero.º cierre' : ''}',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: pal.claro(devuelta ? const Color(0xFFFDECEC) : const Color(0xFFE7F6EC)),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  devuelta ? 'Devuelta' : 'Sin obs.',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: pal.oscuro(devuelta ? _rojo : _verde)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 5),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: pal.borde))),
            child: Row(
              children: [
                Expanded(flex: 4, child: Text('Concepto', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.gris))),
                Expanded(flex: 3, child: Text('Antes', textAlign: TextAlign.right, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.gris))),
                Expanded(flex: 3, child: Text('Queda', textAlign: TextAlign.right, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.gris))),
              ],
            ),
          ),
          for (final k in cols) _filaComparativa(k),
          if (sops.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('Comprobantes de ${aTexto(c['tienda'])}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.tinta)),
            const SizedBox(height: 8),
            for (final s in sops) _tarjetaSoporteCuadre(cid, s),
          ],
        ],
      ),
    );
  }

  Widget _filaComparativa(Map<String, dynamic> k) {
    final antes = aNum(k['antes']);
    final ahora = aNum(k['ahora']);
    final moneda = aTexto(k['moneda']);
    final cambia = (ahora - antes).abs() >= 0.005;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 5),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: pal.rayaSuave))),
      child: Row(
        children: [
          Expanded(flex: 4, child: Text(aTexto(k['etiqueta']), style: TextStyle(fontSize: 12, color: pal.tinta2))),
          Expanded(
            flex: 3,
            child: Text(
              '$moneda ${formatoMonto(antes)}',
              textAlign: TextAlign.right,
              style: TextStyle(fontSize: 12, color: pal.gris, fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              '$moneda ${formatoMonto(ahora)}',
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 12,
                fontWeight: cambia ? FontWeight.w800 : FontWeight.w600,
                color: cambia ? pal.oscuro(_naranja) : pal.tinta,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _tarjetaSoporteCuadre(int cid, Map<String, dynamic> s) {
    final campo = aTexto(s['campo']);
    final quitar = aTexto(s['quitar']);
    final etiqueta = aTexto(s['etiqueta']);
    final estado = aTexto(s['estado']);
    final multiple = aBool(s['multiple']);
    final max = aInt(s['maximo']) > 0 ? aInt(s['maximo']) : 5;
    final existentes = aListaDeMapas(s['archivos']);
    final inpName = campoArchivoCuadre(cid, campo, multiple);
    final nuevos = _archivos[inpName] ?? const <ArchivoSoporteLocal>[];

    final (bFondo, bLetra, bTxt) = switch (estado) {
      'rechazado' => (const Color(0xFFFDECEC), _rojo, 'Rechazado'),
      'falta' => (const Color(0xFFFFF4E5), _ambar, 'Falta'),
      'sin_monto' => (const Color(0xFFF1F5F9), pal.gris, 'En 0,00'),
      _ => (const Color(0xFFE7F6EC), _verde, 'Bien'),
    };
    final colorBorde = estado == 'rechazado'
        ? _rojo
        : (estado == 'falta' ? _ambar : (estado == 'bien' ? _verde : pal.borde));

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: pal.superficie,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: pal.claro(colorBorde)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(etiqueta, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.tinta)),
                    Text(
                      estado == 'rechazado' ? 'Quita el rechazado y sube otro' : 'Máximo $max',
                      style: TextStyle(fontSize: 11.5, color: pal.gris),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: pal.claro(bFondo), borderRadius: BorderRadius.circular(999)),
                child: Text(bTxt, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: pal.oscuro(bLetra))),
              ),
            ],
          ),
          if (existentes.isNotEmpty || nuevos.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final a in existentes) _miniaturaExistente(cid, quitar, etiqueta, multiple, a),
                for (var i = 0; i < nuevos.length; i++) _miniaturaNueva(inpName, i, nuevos[i]),
              ],
            ),
          ],
          const SizedBox(height: 8),
          OutlinedButton.icon(
            key: ValueKey('btn_subir_$inpName'),
            onPressed: () => _subirSoporte(cid, s),
            style: OutlinedButton.styleFrom(
              foregroundColor: pal.tinta,
              backgroundColor: pal.tarjeta,
              side: BorderSide(color: pal.borde),
              minimumSize: const Size(0, 38),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
            ),
            icon: const Icon(Icons.attach_file_rounded, size: 17),
            label: Text(nuevos.isNotEmpty ? 'Agregar más' : 'Subir nuevo comprobante', style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  Widget _miniaturaExistente(int cid, String quitar, String etiqueta, bool multiple, Map<String, dynamic> a) {
    final nombre = aTexto(a['nombre']);
    final rechazado = aBool(a['rechazado']);
    final qKey = '$cid|$quitar|$nombre';
    final quitado = _quitar.contains(qKey);
    final url = _urlSoporte(aTexto(a['url']));
    final pdf = aBool(a['pdf']) || esPdf(url);

    return SizedBox(
      width: 92,
      child: Column(
        children: [
          Opacity(
            opacity: quitado ? 0.35 : 1,
            child: GestureDetector(
              onTap: () => _abrirExistente(a, etiqueta),
              child: Container(
                width: 92,
                height: 76,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: pal.tarjeta,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: rechazado ? _rojo : pal.borde, width: rechazado ? 2 : 1),
                ),
                child: pdf
                    ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.picture_as_pdf_rounded, color: _rojo), Text('PDF', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: pal.tinta2))]))
                    : FotoDeRed(url, fit: BoxFit.cover),
              ),
            ),
          ),
          if (multiple)
            InkWell(
              key: ValueKey('chk_quitar_$qKey'),
              onTap: () => setState(() {
                if (quitado) {
                  _quitar.remove(qKey);
                } else {
                  _quitar.add(qKey);
                }
              }),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 24,
                    height: 28,
                    child: Checkbox(
                      value: quitado,
                      onChanged: (v) => setState(() {
                        if (v == true) {
                          _quitar.add(qKey);
                        } else {
                          _quitar.remove(qKey);
                        }
                      }),
                    ),
                  ),
                  Text('Quitar', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: pal.tinta2)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _miniaturaNueva(String inpName, int idx, ArchivoSoporteLocal f) {
    final pdf = f.nombre.toLowerCase().endsWith('.pdf') || f.tipo == 'application/pdf';
    return Stack(
      children: [
        Container(
          width: 92,
          height: 76,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: pal.tarjeta,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: pal.azulPrimario, width: 1.5),
          ),
          child: pdf
              ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.picture_as_pdf_rounded, color: _rojo), Text('PDF', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: pal.tinta2))]))
              : Image.file(
                  f.archivo,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => Center(child: Icon(Icons.image_outlined, color: pal.gris)),
                ),
        ),
        Positioned(
          top: 2,
          right: 2,
          child: GestureDetector(
            key: ValueKey('rm_cuadre_${inpName}_$idx'),
            onTap: () => setState(() => _archivos[inpName]?.removeAt(idx)),
            child: Container(
              width: 22,
              height: 22,
              decoration: const BoxDecoration(color: Color(0xCC0F172A), shape: BoxShape.circle),
              alignment: Alignment.center,
              child: const Icon(Icons.close_rounded, size: 14, color: Colors.white),
            ),
          ),
        ),
      ],
    );
  }
}

class _PagoEditable {
  _PagoEditable({
    this.id,
    required this.method,
    required this.amount,
    this.montoBs,
    this.tasaAplicada,
    this.puntoVentaId,
    required String referencia,
    required this.isReturn,
    required this.bloqueado,
    this.motivo = '',
    required bool esBs,
  })  : ctrlMonto = TextEditingController(
          text: esBs ? (montoBs ?? 0).toStringAsFixed(2) : amount.toStringAsFixed(2),
        ),
        ctrlRef = TextEditingController(text: referencia);

  final int? id;
  String method;
  double amount;
  double? montoBs;
  double? tasaAplicada;
  int? puntoVentaId;
  final int isReturn;
  final bool bloqueado;
  final String motivo;
  final TextEditingController ctrlMonto;
  final TextEditingController ctrlRef;

  void dispose() {
    ctrlMonto.dispose();
    ctrlRef.dispose();
  }
}

class _EditarVentaCuadrePantalla extends StatefulWidget {
  const _EditarVentaCuadrePantalla({required this.api, required this.cierreId, required this.ventaId});

  final Api api;
  final int cierreId;
  final int ventaId;

  @override
  State<_EditarVentaCuadrePantalla> createState() => _EditarVentaCuadrePantallaState();
}

class _EditarVentaCuadrePantallaState extends State<_EditarVentaCuadrePantalla> {
  Map<String, dynamic>? _datos;
  String? _error;
  bool _cargando = true;
  bool _guardando = false;
  final List<_PagoEditable> _pagos = [];

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    for (final p in _pagos) {
      p.dispose();
    }
    super.dispose();
  }

  double _r2(double v) => (v * 100).round() / 100;
  double _r4(double v) => (v * 10000).round() / 10000;

  Set<String> get _metodosBs {
    final raw = _datos?['metodos_bs'];
    if (raw is List) return {for (final x in raw) aTexto(x)};
    return const {};
  }

  Set<String> get _conReferencia {
    final raw = _datos?['con_referencia'];
    if (raw is List) return {for (final x in raw) aTexto(x)};
    return const {};
  }

  Set<String> get _refLetras {
    final raw = _datos?['referencia_letras'];
    if (raw is List) return {for (final x in raw) aTexto(x)};
    return const {};
  }

  double get _tasaDefault {
    final t = aNum(_datos?['tasa']);
    return t > 0 ? t : 1;
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final d = exigirExito(await widget.api.get('/caja-tienda/cierres/${widget.cierreId}/cuadrar/ventas/${widget.ventaId}'));
      if (!mounted) return;
      for (final p in _pagos) {
        p.dispose();
      }
      _pagos.clear();
      final bsSet = {for (final x in (d['metodos_bs'] is List ? d['metodos_bs'] as List : const [])) aTexto(x)};
      for (final p in aListaDeMapas(d['pagos'])) {
        final method = aTexto(p['method']).isEmpty ? 'cash' : aTexto(p['method']);
        _pagos.add(_PagoEditable(
          id: aInt(p['id']) > 0 ? aInt(p['id']) : null,
          method: method,
          amount: aNum(p['amount']),
          montoBs: aNumONulo(p['monto_bs']),
          tasaAplicada: aNumONulo(p['tasa_aplicada']),
          puntoVentaId: aInt(p['punto_venta_id']) > 0 ? aInt(p['punto_venta_id']) : null,
          referencia: aTexto(p['referencia']),
          isReturn: aInt(p['is_return']),
          bloqueado: aBool(p['bloqueado']),
          motivo: aTexto(p['motivo']),
          esBs: bsSet.contains(method),
        ));
      }
      setState(() {
        _datos = d;
        _cargando = false;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _error = e.sinRed ? 'Sin conexión. Revisa tu internet.' : e.mensaje;
      });
    }
  }

  ({double totalFac, double pagado, double dif}) _totales() {
    final totalFac = aNum(aMapa(_datos?['venta'])['final_total']);
    var pagado = 0.0;
    for (final p in _pagos) {
      pagado += p.amount * (p.isReturn != 0 ? -1 : 1);
    }
    pagado = _r4(pagado);
    return (totalFac: totalFac, pagado: pagado, dif: _r4(totalFac - pagado));
  }

  void _agregarPago() {
    final falta = _totales().dif;
    final monto = falta > 0 ? falta : 0.0;
    setState(() {
      _pagos.add(_PagoEditable(
        method: 'cash',
        amount: monto,
        referencia: '',
        isReturn: 0,
        bloqueado: false,
        esBs: false,
      ));
    });
  }

  Future<void> _guardar() async {
    final d = _datos;
    if (d == null || _guardando) return;
    final venta = aMapa(d['venta']);
    final payload = <String, dynamic>{
      'total': aNum(venta['final_total']),
      'lineas': [
        for (final l in aListaDeMapas(d['lineas'])) {'id': aInt(l['id']), 'precio': aNum(l['precio'])},
      ],
      'pagos': [
        for (final p in _pagos)
          if (!p.bloqueado)
            {
              'id': p.id,
              'method': p.method,
              'amount': _r4(p.amount),
              'monto_bs': _metodosBs.contains(p.method) ? _r2(p.montoBs ?? 0) : null,
              'tasa_aplicada': _metodosBs.contains(p.method) ? ((p.tasaAplicada ?? 0) > 0 ? p.tasaAplicada : _tasaDefault) : null,
              'punto_venta_id': p.method == 'card' ? p.puntoVentaId : null,
              'referencia': _conReferencia.contains(p.method) ? p.ctrlRef.text.trim() : null,
            },
      ],
      'huella': aTexto(d['huella']),
    };

    setState(() => _guardando = true);
    try {
      final r = exigirExito(await widget.api.postJson('/caja-tienda/cierres/${widget.cierreId}/cuadrar/ventas/${widget.ventaId}', payload));
      if (!mounted) return;
      avisoCorto(context, aTexto(r['msg']).trim().isNotEmpty ? aTexto(r['msg']).trim() : 'Venta cuadrada.');
      Navigator.of(context).pop(true);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _guardando = false);
      avisoCorto(context, e.sinRed ? 'Sin conexión.' : e.mensaje, mal: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _datos;
    final venta = aMapa(d?['venta']);
    final metodos = aMapa(d?['metodos']);
    final puntos = aListaDeMapas(d?['puntos']);
    final tot = _totales();

    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(
        backgroundColor: pal.fondo,
        surfaceTintColor: Colors.transparent,
        foregroundColor: pal.tinta,
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Factura ${aTexto(venta['invoice_no'])}', style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800)),
            if (d != null)
              Text(
                'Total fijo: \$ ${formatoMonto(tot.totalFac)}',
                style: TextStyle(fontSize: 12, color: pal.gris, fontFeatures: const [FontFeature.tabularFigures()]),
              ),
          ],
        ),
      ),
      body: _cargando || d == null
          ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)
          : ListView(
              padding: EdgeInsets.fromLTRB(14, 12, 14, 24 + MediaQuery.paddingOf(context).bottom),
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('SUMA DE PAGOS', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: pal.gris)),
                          Text(
                            '\$ ${formatoMonto(tot.pagado)}',
                            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()]),
                          ),
                        ],
                      ),
                      _chipDiferencia(tot.dif),
                    ],
                  ),
                ),
                for (var i = 0; i < _pagos.length; i++) _tarjetaPago(i, _pagos[i], metodos, puntos),
                OutlinedButton(
                  key: const ValueKey('btn_agregar_pago_cuadre'),
                  onPressed: _agregarPago,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: pal.tinta,
                    backgroundColor: pal.tarjeta,
                    side: BorderSide(color: pal.borde),
                    minimumSize: const Size.fromHeight(44),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: const Text('+ Agregar otra forma de pago', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ],
            ),
      bottomNavigationBar: _cargando || d == null
          ? null
          : SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                decoration: BoxDecoration(color: pal.fondo, border: Border(top: BorderSide(color: pal.borde))),
                child: Row(
                  children: [
                    OutlinedButton(
                      onPressed: _guardando ? null : () => Navigator.of(context).pop(false),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: pal.tinta,
                        side: BorderSide(color: pal.borde),
                        minimumSize: const Size(0, 44),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      child: const Text('Cancelar'),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        key: const ValueKey('btn_guardar_venta_cuadre'),
                        onPressed: _guardando ? null : _guardar,
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF0F766E),
                          foregroundColor: Colors.white,
                          minimumSize: const Size(0, 44),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        child: Text(_guardando ? 'Guardando…' : '✓ Guardar pagos de la venta', style: const TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _chipDiferencia(double dif) {
    final (fondo, letra, txt) = dif.abs() < 0.01
        ? (const Color(0xFFE7F6EC), _verde, 'Cuadra exacto ✓')
        : (dif > 0
            ? (const Color(0xFFFDECEC), _rojo, 'Faltan \$ ${formatoMonto(dif)}')
            : (const Color(0xFFFFF4E5), _ambar, 'Sobran \$ ${formatoMonto(dif.abs())}'));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: pal.claro(fondo), borderRadius: BorderRadius.circular(999)),
      child: Text(txt, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.oscuro(letra))),
    );
  }

  Widget _tarjetaPago(int idx, _PagoEditable p, Map<String, dynamic> metodos, List<Map<String, dynamic>> puntos) {
    if (p.bloqueado) {
      return Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(p.isReturn != 0 ? 'Vuelto' : (aTexto(metodos[p.method]).isEmpty ? p.method : aTexto(metodos[p.method])),
                    style: TextStyle(fontWeight: FontWeight.w800, color: pal.tinta)),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(color: pal.rayaSuave, borderRadius: BorderRadius.circular(999)),
                  child: Text('Bloqueado', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: pal.gris)),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${p.isReturn != 0 ? '-' : ''}\$ ${formatoMonto(p.amount)}${p.montoBs != null ? ' · Bs ${formatoMonto(p.montoBs!)}' : ''}',
              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.tinta2, fontFeatures: const [FontFeature.tabularFigures()]),
            ),
            if (p.motivo.isNotEmpty) Text(p.motivo, style: TextStyle(fontSize: 12, color: pal.gris)),
          ],
        ),
      );
    }

    final esBs = _metodosBs.contains(p.method);
    final tasaPago = (p.tasaAplicada ?? 0) > 0 ? p.tasaAplicada! : _tasaDefault;
    final hintRef = _refLetras.contains(p.method) ? '6 o más letras/números (puede separar con /)' : '6 a 12 dígitos (puede separar con /)';

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('Pago #${idx + 1}', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.tinta)),
              TextButton.icon(
                onPressed: () => setState(() {
                  final rem = _pagos.removeAt(idx);
                  rem.dispose();
                }),
                style: TextButton.styleFrom(foregroundColor: pal.oscuro(_rojo), visualDensity: VisualDensity.compact),
                icon: const Icon(Icons.delete_outline_rounded, size: 17),
                label: const Text('Quitar', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          DropdownButtonFormField<String>(
            initialValue: metodos.containsKey(p.method) ? p.method : null,
            decoration: InputDecoration(
              labelText: 'Método de pago',
              isDense: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            ),
            items: [
              for (final e in metodos.entries)
                DropdownMenuItem(value: e.key, child: Text(aTexto(e.value))),
            ],
            onChanged: (v) {
              if (v == null) return;
              setState(() {
                p.method = v;
                final tasa = (p.tasaAplicada ?? 0) > 0 ? p.tasaAplicada! : _tasaDefault;
                if (_metodosBs.contains(v)) {
                  p.tasaAplicada = tasa;
                  p.montoBs = _r2(p.amount * tasa);
                  p.ctrlMonto.text = p.montoBs!.toStringAsFixed(2);
                } else {
                  p.montoBs = null;
                  p.ctrlMonto.text = p.amount.toStringAsFixed(2);
                }
                if (v != 'card') p.puntoVentaId = null;
              });
            },
          ),
          const SizedBox(height: 10),
          TextField(
            key: ValueKey('cuadre_pago_monto_$idx'),
            controller: p.ctrlMonto,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: esBs ? 'Monto en Bolívares (Tasa Bs ${formatoMonto(tasaPago)})' : 'Monto en Dólares (\$)',
              isDense: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onChanged: (txtVal) {
              final numVal = double.tryParse(txtVal.replaceAll(',', '.')) ?? 0;
              setState(() {
                if (esBs) {
                  p.montoBs = numVal;
                  p.tasaAplicada = tasaPago;
                  p.amount = _r4(numVal / tasaPago);
                } else {
                  p.amount = numVal;
                  p.montoBs = null;
                }
              });
            },
          ),
          if (esBs)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Equivale a \$ ${formatoMonto(p.amount)}',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.oscuro(const Color(0xFF0E7490))),
              ),
            ),
          if (p.method == 'card' && puntos.isNotEmpty) ...[
            const SizedBox(height: 10),
            DropdownButtonFormField<int?>(
              initialValue: puntos.any((pt) => aInt(pt['id']) == p.puntoVentaId) ? p.puntoVentaId : null,
              decoration: InputDecoration(
                labelText: 'Punto de venta',
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
              items: [
                const DropdownMenuItem<int?>(value: null, child: Text('Selecciona un punto…')),
                for (final pt in puntos)
                  DropdownMenuItem<int?>(
                    value: aInt(pt['id']),
                    child: Text('${aTexto(pt['nombre'])}${aTexto(pt['serial']).isEmpty ? '' : ' · ${aTexto(pt['serial'])}'}'),
                  ),
              ],
              onChanged: (v) => setState(() => p.puntoVentaId = v),
            ),
          ],
          if (_conReferencia.contains(p.method)) ...[
            const SizedBox(height: 10),
            TextField(
              key: ValueKey('cuadre_pago_ref_$idx'),
              controller: p.ctrlRef,
              decoration: InputDecoration(
                labelText: 'Referencia bancaria',
                helperText: hintRef,
                helperMaxLines: 2,
                hintText: 'Ej: 123456',
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
