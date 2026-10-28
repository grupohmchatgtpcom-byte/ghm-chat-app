import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../estado/compra_telefono_estado.dart';
import '../modelos/fichas.dart';
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/apariencia.dart';
import '../ui/ficha_comun.dart';
import 'visor_imagenes.dart';

// «Verificar y cargar como compra» NATIVO (app 0.9.7, 28 oct 2026): los cuatro pasos del flujo para el teléfono de la web
// (`chat/partials/inventario_compra.blade.php`), con sus textos —factura, productos, gastos y revisar— y lo que se le
// paga al proveedor abajo todo el tiempo. La cuenta la hace el servidor (`CompraTelefonoEstado.calcular`); guardar es el
// `store()` de «Agregar compra». Lo abre la hoja de la carga (`InventarioDetallePantalla`), que con lo que devuelve esta
// pantalla ([ResultadoCompraTelefono]) se repinta, o abre la pantalla web para lo que este flujo no lleva.

/// Lo que vuelve a la hoja de la carga: la compra guardada (su mensaje, su referencia y el detalle con que se repinta),
/// la pantalla web para lo que este flujo no lleva ([usarWeb], con el porqué), o por qué no se pudo abrir ([error]).
class ResultadoCompraTelefono {
  const ResultadoCompraTelefono.guardada({required this.msg, required this.compra, this.detalle})
      : usarWeb = null,
        error = null;

  const ResultadoCompraTelefono.web(String motivo)
      : usarWeb = motivo,
        error = null,
        msg = '',
        compra = '',
        detalle = null;

  const ResultadoCompraTelefono.fallo(String mensaje)
      : error = mensaje,
        usarWeb = null,
        msg = '',
        compra = '',
        detalle = null;

  final String msg;
  final String compra;
  final Map<String, dynamic>? detalle;
  final String? usarWeb;
  final String? error;
}

const _pasos = ['Factura', 'Productos', 'Gastos', 'Revisar'];

// Los colores de la web (`.cp-*`), de día; de noche los pasan `pal.claro` (fondos) y `pal.oscuro` (letras).
const _rojo = Color(0xFFB91C1C);
const _rojoBorde = Color(0xFFEF4444);
const _verde = Color(0xFF15803D);
const _ambarFondo = Color(0xFFFFFBEB);
const _ambarBorde = Color(0xFFFDE68A);
const _ambarLetra = Color(0xFF92400E);

/// La pantalla de la compra. [local] guarda lo escrito en el teléfono (sin él, solo mientras está abierta).
class CompraTelefonoPantalla extends StatefulWidget {
  const CompraTelefonoPantalla({super.key, required this.api, required this.id, this.local, this.miId = 0, this.numero = ''});

  final Api api;

  /// La solicitud de carga.
  final int id;
  final AlmacenLocal? local;
  final int miId;

  /// El número de la solicitud, para la cabecera mientras llega el borrador.
  final String numero;

  @override
  State<CompraTelefonoPantalla> createState() => _CompraTelefonoPantallaState();
}

class _CompraTelefonoPantallaState extends State<CompraTelefonoPantalla> {
  late final CompraTelefonoEstado _e =
      CompraTelefonoEstado(api: widget.api, local: widget.local ?? AlmacenEnMemoria(), id: widget.id, miId: widget.miId);
  final _correlativo = TextEditingController();
  final _plazo = TextEditingController();
  final _ref = TextEditingController();
  final _gasto = TextEditingController();
  final _pronto = TextEditingController();
  final _notas = TextEditingController();
  final _picker = ImagePicker();

  /// Dónde está cada cosa que puede tener un error, para llevar la vista hasta ella (`scrollIntoView` de la web).
  final _claves = <String, GlobalKey>{};

  GlobalKey _clave(String k) => _claves.putIfAbsent(k, () => GlobalKey());

  @override
  void initState() {
    super.initState();
    _e.addListener(_alCambiar);
    _abrir();
  }

  @override
  void dispose() {
    _e.removeListener(_alCambiar);
    _e.dispose();
    for (final c in [_correlativo, _plazo, _ref, _gasto, _pronto, _notas]) {
      c.dispose();
    }
    super.dispose();
  }

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  Future<void> _abrir() async {
    await _e.abrir();
    if (!mounted) return;
    final ns = _e.noSoportado;
    if (ns != null) {
      Navigator.of(context).pop(ResultadoCompraTelefono.web(ns));
      return;
    }
    final error = _e.error;
    if (error != null && !_e.errorSinRed) {
      // Ya la verificaron, o no es para este rol: no hay nada que cargar aquí (la hoja se pone al día).
      Navigator.of(context).pop(ResultadoCompraTelefono.fallo(error));
      return;
    }
    _rellenar();
  }

  /// Los recuadros, con lo escrito (al abrir y al seguir con la guardada).
  void _rellenar() {
    final d = _e.d;
    _correlativo.text = aTexto(d['correlativo']);
    _plazo.text = aTexto(d['plazo']);
    _ref.text = aTexto(d['ref_no']);
    _notas.text = aTexto(d['notas']);
    _gasto.text = enCaja(aNum(_e.gasto['monto']));
    _pronto.text = enCaja(aNum(_e.pronto['valor']));
  }

  void _aviso(String t, {bool mal = false}) => avisoCorto(context, t, mal: mal);

  // ── Ir y volver ──

  void _ir(int p) {
    FocusScope.of(context).unfocus();
    _e.irA(p);
  }

  /// El «atrás»: el paso anterior y, en el primero, salir (preguntando si hay algo escrito). Las hojas de abajo las cierra
  /// el propio «atrás» (son rutas).
  Future<void> _atras() async {
    if (_e.guardando) return;
    if (_e.b != null && _e.paso > 1) {
      FocusScope.of(context).unfocus();
      _e.volverA(_e.paso - 1);
      return;
    }
    if (_e.sucio) {
      final salir = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: const Text('¿Salir sin guardar la compra?'),
          content: const Text('Lo escrito queda guardado en este teléfono para la próxima vez; las fotos y documentos, no.'),
          actions: [
            TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Seguir aquí')),
            FilledButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('Salir')),
          ],
        ),
      );
      if (salir != true || !mounted) return;
    }
    Navigator.of(context).pop();
  }

  Future<void> _siguiente() async {
    FocusScope.of(context).unfocus();
    final error = _e.validarPaso();
    if (error != null) {
      _aviso(error, mal: true);
      _llevarAlError();
      return;
    }
    if (_e.paso < _pasos.length) {
      _ir(_e.paso + 1);
      return;
    }
    await _guardar();
  }

  /// Lleva la vista al primer error que se vea (los recuadros en rojo).
  void _llevarAlError() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final k in _e.errores.keys) {
        final ctx = _claves[k]?.currentContext;
        if (ctx != null) {
          Scrollable.ensureVisible(ctx, alignment: 0.3, duration: const Duration(milliseconds: 250));
          return;
        }
      }
    });
  }

  Future<void> _guardar() async {
    final sinPrecio = _e.sinPrecio;
    if (sinPrecio > 0) {
      final seguir = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          content: Text('${sinPrecio == 1 ? 'Un producto va' : '$sinPrecio productos van'} sin precio (en 0). ¿Guardar así?'),
          actions: [
            TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Ponerle precio')),
            FilledButton(onPressed: () => Navigator.of(d).pop(true), child: const Text('Guardar así')),
          ],
        ),
      );
      if (seguir != true || !mounted) return;
    }
    final error = await _e.guardar();
    if (!mounted) return;
    if (error != null) {
      _aviso(error, mal: true);
      _llevarAlError();
      return;
    }
    final r = _e.guardada ?? const <String, dynamic>{};
    final compra = aTexto(r['compra']).trim();
    final msg = aTexto(r['msg']).trim();
    Navigator.of(context).pop(ResultadoCompraTelefono.guardada(
      msg: msg.isNotEmpty ? msg : (compra.isEmpty ? 'Compra guardada.' : 'Compra $compra guardada: la carga quedó verificada.'),
      compra: compra,
      detalle: r['detalle'] is Map<String, dynamic> ? r['detalle'] as Map<String, dynamic> : null,
    ));
  }

  // ── Pintar ──

  @override
  Widget build(BuildContext context) {
    final listo = _e.b != null;
    final sol = _e.solicitud;
    final sub = listo ? [aTexto(sol['numero']), aTexto(sol['tienda'])].where((x) => x.isNotEmpty).join(' · ') : (widget.numero.isEmpty ? 'Un momento…' : widget.numero);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _atras();
      },
      child: Stack(
        children: [
          Scaffold(
            backgroundColor: pal.pantalla(pal.superficie),
            appBar: AppBar(
              backgroundColor: pal.tarjeta,
              leading: IconButton(
                tooltip: 'Atrás',
                onPressed: _atras,
                icon: Icon(listo && _e.paso > 1 ? Icons.arrow_back_rounded : Icons.close_rounded),
              ),
              titleSpacing: 0,
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Cargar la compra', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.tinta)),
                  Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: pal.gris)),
                ],
              ),
              bottom: listo
                  ? PreferredSize(preferredSize: const Size.fromHeight(46), child: _Pasos(paso: _e.paso, alIr: (n) => _e.volverA(n)))
                  : null,
            ),
            body: listo ? _cuerpo() : CargandoFicha(error: _e.cargando ? null : _e.error, alReintentar: _e.cargando ? null : _abrir),
            bottomNavigationBar: listo ? _pie() : null,
          ),
          if (_e.guardando) Positioned.fill(child: _Guardando(progreso: _e.progreso, conArchivos: _e.docs.isNotEmpty || _e.fotos.isNotEmpty)),
        ],
      ),
    );
  }

  Widget _cuerpo() {
    final hijos = switch (_e.paso) {
      1 => _pasoFactura(),
      2 => _pasoProductos(),
      3 => _pasoGastos(),
      _ => _pasoRevisar(),
    };
    // Un paso nuevo empieza arriba (cada paso es su propio scroll).
    return SingleChildScrollView(
      key: ValueKey('paso${_e.paso}'),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: hijos),
    );
  }

  /// Abajo, siempre: lo que se le paga al proveedor y el paso siguiente (en el último, guardar).
  Widget _pie() {
    final ultimo = _e.paso == _pasos.length;
    final total = _e.calc == null ? '—' : usdCompra(aNum(_e.totales['total_proveedor']));
    return Material(
      color: pal.tarjeta,
      elevation: 8,
      shadowColor: const Color(0x330F172A),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('A pagar al proveedor', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.gris)),
                      AnimatedOpacity(
                        duration: const Duration(milliseconds: 150),
                        opacity: _e.esperando ? 0.45 : 1,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(total,
                              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 132, maxWidth: 200),
                child: FilledButton(
                  onPressed: _e.guardando ? null : _siguiente,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    backgroundColor: ultimo ? _verde : null,
                    foregroundColor: ultimo ? Colors.white : null,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: Text(ultimo ? 'Guardar compra pendiente' : 'Siguiente',
                      textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Paso 1: la factura, las fotos, el proveedor y la negociación ──

  List<Widget> _pasoFactura() {
    final e = _e.errores;
    final g = _e.guardado;
    final prov = _e.proveedor;
    final deSolicitud = _e.proveedorDeLaSolicitud;
    final tienda = _e.adjuntosTienda;
    return [
      if (g != null) _borrador(g.cuando),
      _Bloque(
        key: _clave('adjuntos'),
        titulo: 'Factura y fotos',
        ayuda: 'La foto o el PDF de la factura del proveedor, y las fotos de la mercancía si las hay.',
        malo: e.containsKey('adjuntos'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SubTitulo('Factura o comprobante', '${_e.docs.length} de ${_e.maxArchivos}'),
            _archivos('docs'),
            const SizedBox(height: 14),
            _SubTitulo('Fotos de la mercancía', '${_e.fotos.length} de ${_e.maxArchivos}'),
            _archivos('fotos'),
            if (tienda.isNotEmpty) ...[
              const SizedBox(height: 14),
              _SubTitulo('Las que mandó la tienda', '${tienda.length}'),
              _deLaTienda(tienda),
            ],
            _Error(e['adjuntos']),
          ],
        ),
      ),
      _Bloque(
        titulo: 'Proveedor y factura',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Tocable(
              key: _clave('proveedor'),
              malo: e.containsKey('proveedor'),
              alTocar: () => _buscar('proveedor'),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(prov == null ? 'Elige el proveedor' : aTexto(prov['nombre']),
                            style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: pal.tinta)),
                        Text(
                          prov == null
                              ? 'Búscalo por nombre o código'
                              : (aTexto(prov['empresa']).isNotEmpty
                                  ? aTexto(prov['empresa'])
                                  : (deSolicitud != null && aInt(deSolicitud['id']) == aInt(prov['id']) ? 'El de la solicitud de la tienda' : 'Elegido aquí')),
                          style: TextStyle(fontSize: 12.5, color: pal.gris),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text('Cambiar', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.tgAzulTexto)),
                ],
              ),
            ),
            _Error(e['proveedor']),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _Campo(
                    etiqueta: 'Nro. de la factura',
                    child: _Entrada(
                      controller: _correlativo,
                      formato: [LengthLimitingTextInputFormatter(100)],
                      alCambiar: (v) => _e.poner('correlativo', v),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _Campo(
                    etiqueta: 'Plazo de pago (días)',
                    child: _Entrada(
                      controller: _plazo,
                      pista: 'Sin plazo',
                      teclado: TextInputType.number,
                      formato: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
                      alCambiar: (v) => _e.poner('plazo', v.isEmpty ? '' : aInt(v)),
                    ),
                  ),
                ),
              ],
            ),
            _Campo(
              key: _clave('fecha'),
              etiqueta: 'Fecha de la compra',
              child: _Tocable(
                malo: e.containsKey('fecha'),
                alTocar: _elegirFecha,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(aTexto(_e.d['fecha']).isEmpty ? 'Elige la fecha' : fechaErp(aTexto(_e.d['fecha'])),
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: pal.tinta)),
                    ),
                    Icon(Icons.calendar_month_rounded, size: 20, color: pal.gris),
                  ],
                ),
              ),
            ),
            _Error(e['fecha']),
            _Campo(
              etiqueta: 'Referencia · opcional',
              child: _Entrada(
                controller: _ref,
                pista: _e.refSugerida.isEmpty ? '' : 'Si la dejas vacía: ${_e.refSugerida}',
                formato: [LengthLimitingTextInputFormatter(191)],
                alCambiar: (v) => _e.poner('ref_no', v),
              ),
            ),
          ],
        ),
      ),
      _Bloque(
        key: _clave('tasa'),
        titulo: 'Tipo de negociación',
        ayuda: 'A qué tasa se manejó la compra. Solo se anota: no cambia ningún monto.',
        malo: e.containsKey('tasa'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Segmentado(
              opciones: _e.tasas,
              valor: aTexto(_e.d['tasa']),
              grande: true,
              malo: e.containsKey('tasa'),
              alElegir: (v) => _e.poner('tasa', v),
            ),
            _Error(e['tasa']),
          ],
        ),
      ),
    ];
  }

  /// «Tienes esta compra a medio cargar en este teléfono»: seguir con ella o empezar de nuevo.
  Widget _borrador(DateTime cuando) {
    String dos(int n) => n.toString().padLeft(2, '0');
    final h = cuando.hour % 12 == 0 ? 12 : cuando.hour % 12;
    final hora = '${dos(cuando.day)}/${dos(cuando.month)}/${cuando.year}, $h:${dos(cuando.minute)} ${cuando.hour >= 12 ? 'p. m.' : 'a. m.'}';
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: pal.claro(const Color(0xFFEFF6FF)),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: pal.claro(const Color(0xFFBFDBFE))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Tienes esta compra a medio cargar en este teléfono (del $hora).',
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFF1E3A8A)))),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                onPressed: () {
                  _e.seguirGuardado();
                  _rellenar();
                },
                child: const Text('Seguir con ella'),
              ),
              OutlinedButton(onPressed: _e.empezarDeNuevo, child: const Text('Empezar de nuevo')),
            ],
          ),
        ],
      ),
    );
  }

  /// Las miniaturas de la factura o de las fotos, y el recuadro para agregar (mientras quepan).
  Widget _archivos(String cual) {
    final lista = cual == 'docs' ? _e.docs : _e.fotos;
    final imagenes = [for (final a in lista) if (a.esImagen) a];
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (var i = 0; i < lista.length; i++)
          _Miniatura(
            a: lista[i],
            alVer: lista[i].esImagen
                ? () => verImagenes(context, [for (final x in imagenes) FileImage(x.archivo)],
                    inicial: imagenes.indexOf(lista[i]), titulo: cual == 'docs' ? 'Factura' : 'Fotos de la mercancía')
                : null,
            alQuitar: () => _e.quitarArchivo(cual, i),
          ),
        if (lista.length < _e.maxArchivos)
          _Agregar(texto: cual == 'docs' ? 'Factura' : 'Foto', alTocar: () => _elegirArchivos(cual)),
      ],
    );
  }

  /// Lo que mandó la tienda con su solicitud: las fotos se ven a pantalla completa; los documentos se abren.
  Widget _deLaTienda(List<Map<String, dynamic>> lista) {
    final fotos = [for (final a in lista) if (aTexto(a['tipo']) == 'foto') a];
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final a in lista)
          Semantics(
            button: true,
            label: '${aTexto(a['tipo']) == 'foto' ? 'Ver' : 'Abrir'} ${aTexto(a['nombre'])}',
            child: GestureDetector(
              onTap: aTexto(a['tipo']) == 'foto'
                  ? () => verImagenes(context, [for (final f in fotos) NetworkImage(urlDelSitio(aTexto(f['url'])))],
                      inicial: fotos.indexOf(a), titulo: 'De la tienda')
                  : () => abrirEnlace(context, urlDelSitio(aTexto(a['url']))),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  width: 48,
                  height: 48,
                  color: pal.borde,
                  alignment: Alignment.center,
                  child: aTexto(a['tipo']) == 'foto'
                      ? Image.network(urlDelSitio(aTexto(a['url'])),
                          width: 48, height: 48, fit: BoxFit.cover, errorBuilder: (_, __, ___) => Icon(Icons.broken_image_outlined, color: pal.gris))
                      : const Text('📄', style: TextStyle(fontSize: 20)),
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// La factura: foto (cámara o galería, ya achicadas por Android) o un archivo; la mercancía: fotos.
  Future<void> _elegirArchivos(String cual) async {
    final docs = cual == 'docs';
    final libres = _e.maxArchivos - (docs ? _e.docs.length : _e.fotos.length);
    if (libres <= 0) {
      _aviso('Como máximo ${_e.maxArchivos} ${docs ? 'documentos' : 'fotos'}.', mal: true);
      return;
    }
    final opcion = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: pal.tarjeta,
      builder: (h) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(leading: const Icon(Icons.photo_camera_rounded), title: const Text('Tomar foto'), onTap: () => Navigator.of(h).pop('camara')),
            ListTile(leading: const Icon(Icons.photo_library_rounded), title: const Text('Elegir de la galería'), onTap: () => Navigator.of(h).pop('galeria')),
            if (docs)
              ListTile(
                leading: const Icon(Icons.picture_as_pdf_rounded),
                title: const Text('Elegir un archivo (PDF…)'),
                onTap: () => Navigator.of(h).pop('archivo'),
              ),
          ],
        ),
      ),
    );
    if (opcion == null || !mounted) return;
    try {
      var elegidos = <File>[];
      switch (opcion) {
        case 'camara':
          final x = await _picker.pickImage(source: ImageSource.camera, maxWidth: 1600, maxHeight: 1600, imageQuality: 70);
          if (x != null) elegidos = [File(x.path)];
        case 'galeria':
          final xs = await _picker.pickMultiImage(maxWidth: 1600, maxHeight: 1600, imageQuality: 70, limit: libres > 1 ? libres : null);
          elegidos = [for (final x in xs) File(x.path)];
        default:
          final r = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: _e.extDocumento, allowMultiple: libres > 1);
          elegidos = [
            for (final f in r?.files ?? const <PlatformFile>[])
              if (f.path case final p?) File(p),
          ];
      }
      if (elegidos.isEmpty || !mounted) return;
      final aviso = _e.agregarArchivos(cual, elegidos);
      if (aviso != null) _aviso(aviso, mal: true);
    } on PlatformException {
      if (mounted) _aviso(opcion == 'camara' ? 'No se pudo abrir la cámara.' : 'No se pudo abrir la galería ni los archivos.', mal: true);
    }
  }

  Future<void> _elegirFecha() async {
    FocusScope.of(context).unfocus();
    final ahora = DateTime.now();
    final actual = DateTime.tryParse(aTexto(_e.d['fecha'])) ?? ahora;
    final dia = await showDatePicker(
      context: context,
      initialDate: actual,
      firstDate: DateTime(2020),
      lastDate: DateTime(ahora.year + 1, 12, 31),
      helpText: 'Fecha de la compra',
    );
    if (dia == null || !mounted) return;
    final hora = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(actual), helpText: 'Hora de la compra');
    if (!mounted) return;
    final h = hora ?? TimeOfDay.fromDateTime(actual);
    String dos(int n) => n.toString().padLeft(2, '0');
    _e.poner('fecha', '${dia.year}-${dos(dia.month)}-${dos(dia.day)}T${dos(h.hour)}:${dos(h.minute)}');
  }

  // ── Paso 2: los productos ──

  List<Widget> _pasoProductos() {
    final omitidas = _e.omitidas;
    final lineas = _e.lineas;
    return [
      if (omitidas.isNotEmpty)
        _Aviso(
          titulo: 'No se pueden cargar (el producto ya no existe):',
          texto: '${omitidas.join('\n')}\nSi llegaron con otro código, agrégalos abajo.',
        ),
      if (_e.errores['lineas'] case final err?) Padding(key: _clave('lineas'), padding: const EdgeInsets.only(bottom: 10), child: _Error(err)),
      for (var i = 0; i < lineas.length; i++)
        _TarjetaLinea(
          key: _clave('linea_$i'),
          l: lineas[i],
          c: _e.calcLinea(i),
          error: _e.errores['linea_$i'],
          alTocar: () => _abrirLinea(i),
        ),
      if (lineas.isEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
          child: Column(
            children: [
              Text('Sin productos', textAlign: TextAlign.center, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta)),
              const SizedBox(height: 4),
              Text('Agrega lo que llegó con el botón de abajo.', textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: pal.gris)),
            ],
          ),
        ),
      OutlinedButton(
        onPressed: () => _buscar('producto'),
        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        child: const Text('＋ Agregar producto'),
      ),
    ];
  }

  Future<void> _abrirLinea(int i) async {
    FocusScope.of(context).unfocus();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: pal.tarjeta,
      builder: (_) => _EditorLinea(e: _e, i: i),
    );
    if (mounted) setState(() {});
  }

  /// Cambiar el proveedor o agregar un producto: la hoja con el buscador. Un producto agregado abre su hoja.
  Future<void> _buscar(String tipo) async {
    FocusScope.of(context).unfocus();
    final i = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: pal.tarjeta,
      builder: (_) => _Buscador(e: _e, tipo: tipo),
    );
    if (!mounted) return;
    if (tipo == 'proveedor') {
      _plazo.text = aTexto(_e.d['plazo']);
      return;
    }
    if (i != null) await _abrirLinea(i);
  }

  // ── Paso 3: el gasto adicional, el pronto pago y el resumen ──

  List<Widget> _pasoGastos() {
    final c = _e.calc;
    final malo = _e.errores.containsKey('pronto');
    final valor = aNum(_e.pronto['valor']);
    final t = _e.totales;
    final base = aNum(c?['pronto_base']);
    final pista = c != null && valor > 0 && !aBool(c['pronto_malo'])
        ? (aTexto(_e.pronto['tipo']) == 'pct'
            ? '= ${usdCompra(aNum(t['pronto_pago']))} menos'
            : '= ${cantCompra(base > 0 ? aNum(t['pronto_pago']) / base * 100 : 0)} % de ${usdCompra(base)}')
        : '';
    return [
      _Bloque(
        titulo: 'Gastos adicionales',
        ayuda: 'Flete, pasaje, descarga…: suben el costo de los productos y no lo que se le debe al proveedor.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Campo(
              etiqueta: 'Total de gastos adicionales',
              child: _Entrada(controller: _gasto, pista: '0', dinero: true, teclado: _decimal, alCambiar: (v) => _e.ponerEn('gasto', 'monto', numCompra(v))),
            ),
            _Campo(
              etiqueta: 'Repartir entre los productos por',
              child: _Segmentado(opciones: _e.repartos, valor: aTexto(_e.gasto['reparto']), alElegir: (v) => _e.ponerEn('gasto', 'reparto', v)),
            ),
            if (aTexto(c?['reparto_aviso']).isNotEmpty) _Pista(aTexto(c?['reparto_aviso'])),
          ],
        ),
      ),
      _Bloque(
        key: _clave('pronto'),
        titulo: 'Descuento por pronto pago',
        ayuda: 'Sobre lo que se le paga, ya con el descuento de cada producto. Baja la deuda y el costo.',
        malo: malo,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                SizedBox(
                  width: 104,
                  child: _Segmentado(opciones: const {'pct': '%', 'monto': '\$'}, valor: aTexto(_e.pronto['tipo']), alElegir: (v) => _e.ponerEn('pronto', 'tipo', v)),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _Entrada(controller: _pronto, pista: '0', teclado: _decimal, malo: malo, alCambiar: (v) => _e.ponerEn('pronto', 'valor', numCompra(v))),
                ),
              ],
            ),
            if (pista.isNotEmpty) _Pista(pista),
            _Error(_e.errores['pronto']),
          ],
        ),
      ),
      _Resumen(c: c),
    ];
  }

  // ── Paso 4: revisar y guardar ──

  List<Widget> _pasoRevisar() {
    final d = _e.d;
    final lineas = _e.lineas;
    final sinPrecio = _e.sinPrecio;
    final general = _e.errores['bloqueo'] ?? _e.errores['general'];
    final plazo = aTexto(d['plazo']);
    final ref = aTexto(d['ref_no']).trim();
    final prov = _e.proveedor;
    return [
      if (general != null && general.isNotEmpty)
        Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            color: pal.claro(const Color(0xFFFEF2F2)),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: pal.claro(const Color(0xFFFECACA))),
          ),
          child: Text(general, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.oscuro(_rojo))),
        ),
      if (sinPrecio > 0)
        _Aviso(
          titulo: sinPrecio == 1 ? 'Un producto va sin precio' : '$sinPrecio productos van sin precio',
          texto: 'Se guardan en 0. Si no es a propósito, ponle el precio en «Productos».',
        ),
      _Bloque(
        titulo: 'Factura y proveedor',
        derecha: _Editar(alTocar: () => _e.volverA(1)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Dato('Proveedor', prov == null ? '—' : aTexto(prov['nombre'])),
            _Dato('Nro. factura', aTexto(d['correlativo']).trim().isEmpty ? '—' : aTexto(d['correlativo']).trim()),
            _Dato('Fecha', aTexto(d['fecha']).isEmpty ? '—' : fechaErp(aTexto(d['fecha']))),
            _Dato('Negociación', _e.tasas[aTexto(d['tasa'])] ?? '—'),
            _Dato('Plazo', plazo.isNotEmpty ? '$plazo días' : 'Sin plazo'),
            _Dato('Referencia', ref.isNotEmpty ? ref : '${_e.refSugerida} (la siguiente)'),
            _Dato('Archivos', '${_e.docs.length} de la factura · ${_e.fotos.length} ${_e.fotos.length == 1 ? 'foto' : 'fotos'}'),
          ],
        ),
      ),
      _Bloque(
        titulo: 'Productos',
        cuenta: '${lineas.length}',
        derecha: _Editar(alTocar: () => _e.volverA(2)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < lineas.length; i++)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 7),
                decoration: BoxDecoration(border: i == 0 ? null : Border(top: BorderSide(color: pal.borde))),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(aTexto(lineas[i]['nombre']), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.tinta)),
                          Text(detalleLinea(lineas[i]), style: TextStyle(fontSize: 12, color: pal.gris)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 130),
                      child: Text(
                        _e.calcLinea(i) == null ? '…' : usdCompra(aNum(_e.calcLinea(i)!['costo_total'])),
                        textAlign: TextAlign.right,
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()]),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
      _Resumen(c: _e.calc),
      _Bloque(
        titulo: 'Notas',
        child: TextField(
          controller: _notas,
          minLines: 3,
          maxLines: 6,
          inputFormatters: [LengthLimitingTextInputFormatter(2000)],
          onChanged: (v) => _e.poner('notas', v),
          decoration: _decoracion(pista: 'Algo que Dirección o la tienda deban saber'),
        ),
      ),
      Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text.rich(
          TextSpan(children: [
            const TextSpan(text: 'Queda '),
            const TextSpan(text: 'pendiente', style: TextStyle(fontWeight: FontWeight.w800)),
            const TextSpan(text: ': Dirección la pasa a Recibido desde la Lista de compras, y entonces entra el stock.'),
          ]),
          style: TextStyle(fontSize: 13, color: pal.gris, height: 1.4),
        ),
      ),
    ];
  }
}

const _decimal = TextInputType.numberWithOptions(decimal: true);

/// El recuadro de los campos de la compra: el de la web (`.pf-campo input`), con el borde rojo si hay error.
InputDecoration _decoracion({String pista = '', bool malo = false, bool dinero = false}) {
  final borde = malo ? pal.oscuro(_rojoBorde) : pal.borde;
  return InputDecoration(
    hintText: pista.isEmpty ? null : pista,
    prefixText: dinero ? '\$ ' : null,
    isDense: true,
    filled: true,
    fillColor: pal.tarjeta,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: borde)),
    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: borde, width: malo ? 1.5 : 1)),
  );
}

/// Un recuadro de texto o de número.
class _Entrada extends StatelessWidget {
  const _Entrada({
    required this.controller,
    required this.alCambiar,
    this.pista = '',
    this.teclado,
    this.formato,
    this.malo = false,
    this.dinero = false,
  });

  final TextEditingController controller;
  final ValueChanged<String> alCambiar;
  final String pista;
  final TextInputType? teclado;
  final List<TextInputFormatter>? formato;
  final bool malo;
  final bool dinero;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: teclado,
      inputFormatters: formato,
      onChanged: alCambiar,
      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()]),
      decoration: _decoracion(pista: pista, malo: malo, dinero: dinero),
    );
  }
}

/// Una etiqueta y su recuadro (`.pf-campo`).
class _Campo extends StatelessWidget {
  const _Campo({super.key, required this.etiqueta, required this.child});

  final String etiqueta;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(etiqueta, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.gris)),
          const SizedBox(height: 6),
          child,
        ],
      ),
    );
  }
}

/// Un bloque de la pantalla (`.pf-bloque`): su título (con algo a la derecha, como «Editar»), la ayuda y lo de dentro; el
/// borde en rojo si algo de dentro tiene un error.
class _Bloque extends StatelessWidget {
  const _Bloque({super.key, required this.child, this.titulo, this.ayuda, this.cuenta, this.derecha, this.malo = false});

  final Widget child;
  final String? titulo;
  final String? ayuda;
  final String? cuenta;
  final Widget? derecha;
  final bool malo;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: malo ? pal.oscuro(_rojoBorde) : pal.borde, width: malo ? 1.5 : 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (titulo != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text.rich(
                      TextSpan(text: titulo, children: [
                        if (cuenta != null) TextSpan(text: '  $cuenta', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.gris)),
                      ]),
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.tinta),
                    ),
                  ),
                  if (derecha != null) derecha!,
                ],
              ),
            ),
          if (ayuda != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(ayuda!, style: TextStyle(fontSize: 13, color: pal.gris, height: 1.35)),
            ),
          child,
        ],
      ),
    );
  }
}

class _SubTitulo extends StatelessWidget {
  const _SubTitulo(this.texto, this.derecha);

  final String texto;
  final String derecha;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(child: Text(texto, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.tinta))),
          const SizedBox(width: 8),
          Text(derecha, style: TextStyle(fontSize: 12, color: pal.gris)),
        ],
      ),
    );
  }
}

class _Error extends StatelessWidget {
  const _Error(this.texto);

  final String? texto;

  @override
  Widget build(BuildContext context) {
    final t = texto;
    if (t == null || t.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(t, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.oscuro(_rojo))),
    );
  }
}

class _Pista extends StatelessWidget {
  const _Pista(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 4),
      child: Text(texto, style: TextStyle(fontSize: 12.5, color: pal.gris, fontFeatures: const [FontFeature.tabularFigures()])),
    );
  }
}

/// Un aviso ámbar (`.pf-aviso`): lo que no detiene, pero hay que saber.
class _Aviso extends StatelessWidget {
  const _Aviso({required this.titulo, required this.texto});

  final String titulo;
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: pal.claro(_ambarFondo),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: pal.claro(_ambarBorde)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(titulo, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.oscuro(_ambarLetra))),
          const SizedBox(height: 2),
          Text(texto, style: TextStyle(fontSize: 13, color: pal.oscuro(_ambarLetra), height: 1.35)),
        ],
      ),
    );
  }
}

/// Una fila que se toca (el proveedor, la fecha), con el borde de los recuadros.
class _Tocable extends StatelessWidget {
  const _Tocable({super.key, required this.child, required this.alTocar, this.malo = false});

  final Widget child;
  final VoidCallback alTocar;
  final bool malo;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: pal.tarjeta,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: malo ? pal.oscuro(_rojoBorde) : pal.borde, width: malo ? 1.5 : 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: alTocar,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(padding: const EdgeInsets.fromLTRB(12, 10, 12, 10), child: child),
        ),
      ),
    );
  }
}

class _Editar extends StatelessWidget {
  const _Editar({required this.alTocar});

  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: alTocar,
      style: TextButton.styleFrom(minimumSize: const Size(48, 36), padding: const EdgeInsets.symmetric(horizontal: 8)),
      child: Text('Editar', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.tgAzulTexto)),
    );
  }
}

/// Un dato de «Revisar»: la etiqueta a la izquierda y el valor en negrita a la derecha (`.pf-dato`).
class _Dato extends StatelessWidget {
  const _Dato(this.etiqueta, this.valor);

  final String etiqueta;
  final String valor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: pal.borde))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ConstrainedBox(constraints: const BoxConstraints(maxWidth: 120), child: Text(etiqueta, style: TextStyle(fontSize: 13, color: pal.gris))),
          const SizedBox(width: 10),
          Expanded(child: Text(valor, textAlign: TextAlign.right, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.tinta))),
        ],
      ),
    );
  }
}

/// Un control segmentado que se elige con el dedo (`.cp-seg`): las opciones del servidor, en su orden.
class _Segmentado extends StatelessWidget {
  const _Segmentado({required this.opciones, required this.valor, required this.alElegir, this.grande = false, this.malo = false});

  final Map<String, String> opciones;
  final String valor;
  final ValueChanged<String> alElegir;
  final bool grande;
  final bool malo;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: pal.borde,
        borderRadius: BorderRadius.circular(12),
        border: malo ? Border.all(color: pal.oscuro(_rojoBorde), width: 1.5) : null,
      ),
      child: Row(
        children: [
          for (final o in opciones.entries)
            Expanded(
              child: Semantics(
                button: true,
                selected: o.key == valor,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => alElegir(o.key),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    constraints: BoxConstraints(minHeight: grande ? 50 : 40),
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    decoration: BoxDecoration(color: o.key == valor ? pal.tarjeta : Colors.transparent, borderRadius: BorderRadius.circular(9)),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        o.value,
                        maxLines: 1,
                        style: TextStyle(fontSize: grande ? 16 : 14, fontWeight: FontWeight.w800, color: o.key == valor ? pal.tinta : pal.gris),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Los cuatro pasos: rayas que se llenan; las hechas se tocan para volver.
class _Pasos extends StatelessWidget {
  const _Pasos({required this.paso, required this.alIr});

  final int paso;
  final ValueChanged<int> alIr;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(11, 0, 11, 6),
      child: Row(
        children: [
          for (var n = 1; n <= _pasos.length; n++)
            Expanded(
              child: Semantics(
                button: n < paso,
                selected: n == paso,
                label: 'Paso $n de ${_pasos.length}',
                child: InkWell(
                  onTap: n < paso ? () => alIr(n) : null,
                  borderRadius: BorderRadius.circular(6),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(3, 4, 3, 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          height: 4,
                          decoration: BoxDecoration(
                            color: n == paso ? pal.tinta : (n < paso ? pal.oscuro(const Color(0xFF94A3B8)) : pal.borde),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(_pasos[n - 1],
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: n == paso ? pal.tinta : pal.gris)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Una factura o una foto elegida: su miniatura (o el 📄 con el nombre) y la ✕ para quitarla.
class _Miniatura extends StatelessWidget {
  const _Miniatura({required this.a, required this.alQuitar, this.alVer});

  final ArchivoCompra a;
  final VoidCallback alQuitar;
  final VoidCallback? alVer;

  @override
  Widget build(BuildContext context) {
    final doc = Padding(
      padding: const EdgeInsets.all(6),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Text('📄', style: TextStyle(fontSize: 20)),
          Text(a.nombre, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: pal.tinta2)),
        ],
      ),
    );
    return SizedBox(
      width: 76,
      height: 76,
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: alVer,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  color: pal.borde,
                  child: a.esImagen ? Image.file(a.archivo, fit: BoxFit.cover, errorBuilder: (_, __, ___) => doc) : doc,
                ),
              ),
            ),
          ),
          Positioned(
            top: 2,
            right: 2,
            child: Semantics(
              button: true,
              label: 'Quitar ${a.nombre}',
              child: GestureDetector(
                onTap: alQuitar,
                child: Container(
                  width: 28,
                  height: 28,
                  decoration: const BoxDecoration(color: Color(0xBF0F172A), shape: BoxShape.circle),
                  child: const Icon(Icons.close_rounded, size: 16, color: Colors.white),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// El recuadro para agregar una factura o una foto (`.cp-adj-mas`).
class _Agregar extends StatelessWidget {
  const _Agregar({required this.texto, required this.alTocar});

  final String texto;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Agregar ${texto.toLowerCase()}',
      child: Material(
        color: pal.claro(const Color(0xFFF8FAFC)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: pal.oscuro(const Color(0xFF94A3B8)), width: 1.5)),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: alTocar,
          child: SizedBox(
            width: 76,
            height: 76,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('+', style: TextStyle(fontSize: 22, height: 1, fontWeight: FontWeight.w800, color: pal.tinta)),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(texto, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.tinta2)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// La foto de un producto, o 📦.
class _FotoProducto extends StatelessWidget {
  const _FotoProducto(this.foto, {this.lado = 46});

  final String foto;
  final double lado;

  @override
  Widget build(BuildContext context) {
    const caja = Center(child: Text('📦', style: TextStyle(fontSize: 20)));
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: lado,
        height: lado,
        color: pal.superficie,
        child: foto.isEmpty ? caja : Image.network(urlDelSitio(foto), width: lado, height: lado, fit: BoxFit.cover, errorBuilder: (_, __, ___) => caja),
      ),
    );
  }
}

/// Un producto de la compra (`.cp-prod`): lo que llegó, su precio y lo que cuesta. Se toca para editarlo.
class _TarjetaLinea extends StatelessWidget {
  const _TarjetaLinea({super.key, required this.l, required this.c, required this.alTocar, this.error});

  final Map<String, dynamic> l;
  final Map<String, dynamic>? c;
  final VoidCallback alTocar;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final malo = error != null;
    final cuenta = c;
    final sub = [aTexto(l['sku']), aTexto(l['declarado']).isNotEmpty ? 'Declaró ${aTexto(l['declarado'])}' : 'Agregado aquí'].where((x) => x.isNotEmpty).join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: malo ? pal.claro(const Color(0xFFFFFAFA)) : pal.tarjeta,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: malo ? pal.oscuro(_rojoBorde) : pal.borde, width: malo ? 1.5 : 1),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: alTocar,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _FotoProducto(aTexto(l['foto'])),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(aTexto(l['nombre']), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.tinta, height: 1.25)),
                          if (sub.isNotEmpty) Text(sub, style: TextStyle(fontSize: 12.5, color: pal.gris)),
                          Text(detalleLinea(l), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
                          if (cuenta != null && aBool(cuenta['sin_precio']))
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Pastilla('Sin precio', fondo: const Color(0xFFFEF3C7), letra: const Color(0xFF92400E)),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 112),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(cuenta == null ? '…' : usdCompra(aNum(cuenta['costo_total'])),
                                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
                          ),
                          if (cuenta != null)
                            Text('${usdCompra(aNum(cuenta['costo_final_unit']))} / u con gastos',
                                textAlign: TextAlign.right, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: pal.oscuro(_verde))),
                        ],
                      ),
                    ),
                  ],
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(error!, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.oscuro(_rojo))),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// El resumen, en los tres bloques de «Agregar compra»: lo que llegó, lo que va al costo y lo que se le paga.
class _Resumen extends StatelessWidget {
  const _Resumen({required this.c});

  final Map<String, dynamic>? c;

  @override
  Widget build(BuildContext context) {
    final cuenta = c;
    if (cuenta == null) {
      return Container(height: 160, margin: const EdgeInsets.only(bottom: 12), decoration: BoxDecoration(color: pal.borde, borderRadius: BorderRadius.circular(14)));
    }
    final t = aMapa(cuenta['totales']);
    final pronto = aNum(t['pronto_pago']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _BloqueResumen(
          titulo: 'Lo que llegó',
          fondo: const Color(0xFFFDF2F8),
          borde: const Color(0xFFFBCFE8),
          letra: const Color(0xFF831843),
          child: LayoutBuilder(
            builder: (context, caja) {
              final ancho = (caja.maxWidth - 24) / 3;
              return Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  for (final (et, v) in [
                    ('Productos', t['productos']),
                    ('Unidades', t['unidades']),
                    ('Cajas o bultos', t['empaques']),
                    ('Litros', t['litros']),
                    ('Peso', t['peso']),
                  ])
                    SizedBox(
                      width: ancho,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(et, style: TextStyle(fontSize: 12, color: pal.oscuro(const Color(0xFF831843)))),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(cantCompra(aNum(v)),
                                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
                          ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
        ),
        _BloqueResumen(
          titulo: 'Al costo, no a la deuda',
          fondo: const Color(0xFFF0FDF4),
          borde: const Color(0xFFBBF7D0),
          letra: const Color(0xFF14532D),
          child: Column(
            children: [
              _Fila('Gastos fijos de los productos', usdCompra(aNum(t['gastos_fijos']))),
              _Fila('Gastos adicionales', usdCompra(aNum(t['gasto_adicional']))),
              _Fila('Descuento en los productos', usdCompra(aNum(t['descuento_productos']))),
              _Fila('Costo con gastos', usdCompra(aNum(t['costo_con_gastos'])), fuerte: true),
            ],
          ),
        ),
        _BloqueResumen(
          titulo: 'Al proveedor',
          fondo: const Color(0xFFFEF2F2),
          borde: const Color(0xFFFECACA),
          letra: const Color(0xFF7F1D1D),
          child: Column(
            children: [
              _Fila('Total de la compra', usdCompra(aNum(t['bruto']))),
              _Fila(
                'Total de descuento',
                '−${usdCompra(aNum(t['total_descuento']))}',
                nota: pronto > 0.004 ? 'productos ${usdCompra(aNum(t['descuento_productos']))} · pronto pago ${usdCompra(pronto)}' : null,
              ),
              _Fila('Total a pagar', usdCompra(aNum(t['total_proveedor'])), fuerte: true),
            ],
          ),
        ),
      ],
    );
  }
}

class _BloqueResumen extends StatelessWidget {
  const _BloqueResumen({required this.titulo, required this.fondo, required this.borde, required this.letra, required this.child});

  final String titulo;
  final Color fondo;
  final Color borde;
  final Color letra;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(color: pal.claro(fondo), borderRadius: BorderRadius.circular(14), border: Border.all(color: pal.claro(borde))),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: pal.oscuro(letra)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(titulo, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.oscuro(letra))),
            ),
            child,
          ],
        ),
      ),
    );
  }
}

/// Una fila del resumen o del total de un producto: el rótulo y su valor (`.cp-fila`); [fuerte], la del total.
class _Fila extends StatelessWidget {
  const _Fila(this.etiqueta, this.valor, {this.fuerte = false, this.nota});

  final String etiqueta;
  final String valor;
  final bool fuerte;
  final String? nota;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: EdgeInsets.only(top: fuerte ? 4 : 0),
      padding: EdgeInsets.only(top: fuerte ? 8 : 4, bottom: 4),
      decoration: fuerte ? const BoxDecoration(border: Border(top: BorderSide(color: Color(0x14000000)))) : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(etiqueta, style: TextStyle(fontSize: fuerte ? 15 : 14, fontWeight: fuerte ? FontWeight.w800 : FontWeight.w500)),
                if (nota != null) Text(nota!, style: const TextStyle(fontSize: 11.5)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(valor,
                  style: TextStyle(
                      fontSize: fuerte ? 19 : 14, fontWeight: fuerte ? FontWeight.w900 : FontWeight.w700, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
            ),
          ),
        ],
      ),
    );
  }
}

/// «Guardando la compra…» sobre todo, con lo que va de los archivos.
class _Guardando extends StatelessWidget {
  const _Guardando({required this.progreso, required this.conArchivos});

  final double progreso;
  final bool conArchivos;

  @override
  Widget build(BuildContext context) {
    final p = (progreso * 100).round();
    final texto = conArchivos && p < 100 ? 'Subiendo los archivos… $p %' : 'Guardando la compra…';
    return Stack(
      children: [
        ModalBarrier(dismissible: false, color: pal.nocturno ? const Color(0xB3000000) : const Color(0xD1F1F5F9)),
        Center(
          child: Material(
            color: pal.tarjeta,
            elevation: 10,
            borderRadius: BorderRadius.circular(16),
            child: Container(
              width: 260,
              padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
              child: Semantics(
                liveRegion: true,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(texto, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta)),
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(minHeight: 6, value: conArchivos && p < 100 ? progreso : null, color: _verde, backgroundColor: pal.borde),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// La hoja de un producto (`abrirLinea` de la web): cómo llegó, cuántos, lo que trae el empaque, el precio, el descuento
/// en % o en $, los gastos fijos, los litros y el peso, y lo que cuesta (la cuenta del servidor). Escribe en la línea y
/// avisa al estado, que pide la cuenta.
class _EditorLinea extends StatefulWidget {
  const _EditorLinea({required this.e, required this.i});

  final CompraTelefonoEstado e;
  final int i;

  @override
  State<_EditorLinea> createState() => _EditorLineaState();
}

class _EditorLineaState extends State<_EditorLinea> {
  final _cajas = TextEditingController();
  final _uds = TextEditingController();
  final _precio = TextEditingController();
  final _desc = TextEditingController();
  final _gasto = TextEditingController();
  final _litros = TextEditingController();
  final _peso = TextEditingController();

  CompraTelefonoEstado get e => widget.e;
  int get i => widget.i;
  Map<String, dynamic>? get _l => i >= 0 && i < e.lineas.length ? e.lineas[i] : null;

  @override
  void initState() {
    super.initState();
    _rellenar();
  }

  @override
  void dispose() {
    for (final c in [_cajas, _uds, _precio, _desc, _gasto, _litros, _peso]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Los recuadros con lo de la línea (al abrir, y cuando un cambio de empaque o de modo de descuento los rehace).
  void _rellenar({bool sinUds = false}) {
    final l = _l;
    if (l == null) return;
    _cajas.text = enCaja(aNum(l['cajas']));
    if (!sinUds) _uds.text = aNum(l['uds']) > 1 ? enCaja(aNum(l['uds'])) : '';
    _precio.text = enCaja(aNum(l['precio']));
    _desc.text = enCaja(aNum(l['desc_valor']));
    _gasto.text = enCaja(aNum(l['gasto_fijo']));
    _litros.text = enCaja(aNum(l['litros_u']));
    _peso.text = enCaja(aNum(l['peso_u']));
  }

  void _cambio() {
    e.lineaCambiada(i);
    setState(() {});
  }

  void _poner(String clave, String v) {
    final l = _l;
    if (l == null) return;
    l[clave] = numCompra(v);
    _cambio();
  }

  void _masMenos(int paso) {
    final l = _l;
    if (l == null) return;
    final n = ((aNum(l['cajas']) + paso) * 10000).round() / 10000;
    l['cajas'] = n < 0 ? 0.0 : n;
    _cajas.text = enCaja(aNum(l['cajas']));
    _cambio();
  }

  Future<void> _quitar() async {
    final l = _l;
    if (l == null) return;
    final si = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        content: Text('¿Quitar «${aTexto(l['nombre'])}» de la compra?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.of(d).pop(true), style: FilledButton.styleFrom(backgroundColor: _rojo), child: const Text('Quitar')),
        ],
      ),
    );
    if (si != true || !mounted) return;
    Navigator.of(context).pop();
    e.quitarLinea(i);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: e,
      builder: (context, _) {
        final l = _l;
        if (l == null) return const SizedBox(height: 120);
        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _cabeza(l),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _cuerpo(l)),
                ),
              ),
              _pie(),
            ],
          ),
        );
      },
    );
  }

  Widget _cabeza(Map<String, dynamic> l) {
    final stock = l['stock'];
    final unidad = aTexto(l['unidad']);
    final sub = [aTexto(l['sku']), if (stock != null) 'Stock en la tienda: ${cantCompra(aNum(stock))}${unidad.isEmpty ? '' : ' $unidad'}'].where((x) => x.isNotEmpty).join(' · ');
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 0, 6, 10),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: pal.borde))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(aTexto(l['nombre']), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.tinta, height: 1.25)),
                if (sub.isNotEmpty) Text(sub, style: TextStyle(fontSize: 12.5, color: pal.gris)),
              ],
            ),
          ),
          IconButton(tooltip: 'Cerrar', onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded)),
        ],
      ),
    );
  }

  List<Widget> _cuerpo(Map<String, dynamic> l) {
    final empaque = aTexto(l['empaque']);
    final unidad = empaque == 'unidad';
    final emp = empaquesTexto[empaque] ?? empaquesTexto['unidad']!;
    final porEmp = unidad ? 'por unidad' : 'por ${emp.$1}';
    final ultima = aMapa(l['ultima']);
    final ult = ultima.isEmpty
        ? ''
        : 'Última compra a este proveedor: ${usdCompra(aNum(ultima['precio_unidad']))} la unidad'
            '${aNum(ultima['descuento']) > 0 ? ' (−${cantCompra(aNum(ultima['descuento']))} %)' : ''}';
    final error = e.errores['linea_$i'];
    final c = e.calcLinea(i);
    final uds = aNum(l['uds']);
    final total = unidad ? aNum(l['cajas']) : aNum(l['cajas']) * uds;
    final desc = aNum(l['desc_valor']);
    final pistaDesc = c != null && desc > 0
        ? (aTexto(l['desc_tipo']) == 'pct' ? '= ${usdCompra(aNum(c['descuento']))} $porEmp' : '= ${cantCompra(aNum(c['desc_pct']))} % del precio')
        : '';
    final medidas = [if (aNum(l['litros_u']) > 0) '${cantCompra(aNum(l['litros_u']))} L', if (aNum(l['peso_u']) > 0) '${cantCompra(aNum(l['peso_u']))} kg'].join(' · ');
    return [
      if (aTexto(l['declarado']).isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text.rich(
            TextSpan(children: [
              const TextSpan(text: 'La tienda declaró '),
              TextSpan(text: aTexto(l['declarado']), style: const TextStyle(fontWeight: FontWeight.w800)),
              const TextSpan(text: '.'),
            ]),
            style: TextStyle(fontSize: 13, color: pal.gris),
          ),
        ),
      if (error != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: _Error(error)),
      _Campo(
        etiqueta: '¿Cómo llegó?',
        child: _Segmentado(
          opciones: e.empaques,
          valor: empaque,
          alElegir: (v) {
            if (v == empaque) return;
            cambiarEmpaqueDe(l, v);
            _rellenar();
            _cambio();
          },
        ),
      ),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: _Campo(
              etiqueta: empaque == 'caja' ? 'Cuántas cajas' : (empaque == 'bulto' ? 'Cuántos bultos' : 'Cuántas unidades'),
              child: Container(
                decoration: BoxDecoration(border: Border.all(color: pal.borde), borderRadius: BorderRadius.circular(12), color: pal.tarjeta),
                child: Row(
                  children: [
                    IconButton(tooltip: 'Uno menos', onPressed: () => _masMenos(-1), icon: const Icon(Icons.remove_rounded)),
                    Expanded(
                      child: TextField(
                        controller: _cajas,
                        keyboardType: _decimal,
                        textAlign: TextAlign.center,
                        onChanged: (v) => _poner('cajas', v),
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()]),
                        decoration: const InputDecoration(isDense: true, border: InputBorder.none, contentPadding: EdgeInsets.symmetric(vertical: 12)),
                      ),
                    ),
                    IconButton(tooltip: 'Uno más', onPressed: () => _masMenos(1), icon: const Icon(Icons.add_rounded)),
                  ],
                ),
              ),
            ),
          ),
          if (!unidad) ...[
            const SizedBox(width: 10),
            Expanded(
              child: _Campo(
                etiqueta: 'Unidades por ${emp.$1}',
                child: _Entrada(
                  controller: _uds,
                  pista: '¿Cuántas?',
                  teclado: _decimal,
                  malo: !(uds > 1),
                  alCambiar: (v) {
                    if (ponerUdsDe(l, numCompra(v))) _rellenar(sinUds: true);
                    _cambio();
                  },
                ),
              ),
            ),
          ],
        ],
      ),
      if (!unidad)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text('= ${cantCompra(total)} unidades', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.tinta2)),
        ),
      _Campo(
        etiqueta: 'Precio $porEmp',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Entrada(controller: _precio, pista: '0', dinero: true, teclado: _decimal, alCambiar: (v) => _poner('precio', v)),
            if (ult.isNotEmpty) _Pista(ult),
          ],
        ),
      ),
      _Campo(
        etiqueta: 'Descuento',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                SizedBox(
                  width: 104,
                  child: _Segmentado(
                    opciones: const {'pct': '%', 'monto': '\$'},
                    valor: aTexto(l['desc_tipo']) == 'monto' ? 'monto' : 'pct',
                    alElegir: (v) {
                      if (v == aTexto(l['desc_tipo'])) return;
                      // El descuento se escribe en uno u otro; al cambiar, el recuadro dice lo mismo en el otro modo.
                      l['desc_valor'] = c == null ? 0.0 : (v == 'monto' ? aNum(c['descuento']) : aNum(c['desc_pct']));
                      l['desc_tipo'] = v;
                      _desc.text = enCaja(aNum(l['desc_valor']));
                      _cambio();
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(child: _Entrada(controller: _desc, pista: '0', teclado: _decimal, alCambiar: (v) => _poner('desc_valor', v))),
              ],
            ),
            if (pistaDesc.isNotEmpty) _Pista(pistaDesc),
          ],
        ),
      ),
      _Campo(
        etiqueta: 'Gastos fijos $porEmp',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Entrada(controller: _gasto, pista: '0', dinero: true, teclado: _decimal, alCambiar: (v) => _poner('gasto_fijo', v)),
            const _Pista('Los de la ficha del producto. Suben el costo, no la deuda.'),
          ],
        ),
      ),
      Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(border: Border.all(color: pal.borde), borderRadius: BorderRadius.circular(12)),
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            title: Text('Litros y peso por unidad', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
            subtitle: medidas.isEmpty ? null : Text(medidas, style: TextStyle(fontSize: 12.5, color: pal.gris)),
            childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _Campo(etiqueta: 'Litros c/u', child: _Entrada(controller: _litros, pista: '0', teclado: _decimal, alCambiar: (v) => _poner('litros_u', v))),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _Campo(etiqueta: 'Peso c/u', child: _Entrada(controller: _peso, pista: '0', teclado: _decimal, alCambiar: (v) => _poner('peso_u', v))),
                  ),
                ],
              ),
              const _Pista('Se guardan en la ficha del producto. Sirven para repartir el flete por litros o peso.'),
            ],
          ),
        ),
      ),
      Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
        decoration: BoxDecoration(
          color: pal.claro(const Color(0xFFF0FDF4)),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: pal.claro(const Color(0xFFBBF7D0))),
        ),
        child: DefaultTextStyle.merge(
          style: TextStyle(color: pal.oscuro(const Color(0xFF14532D))),
          child: c == null
              ? const Padding(padding: EdgeInsets.symmetric(vertical: 6), child: Text('Calculando…'))
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Fila('Total con descuento', usdCompra(aNum(c['costo_total'])), fuerte: true),
                    _Fila('Costo por unidad con gastos', usdCompra(aNum(c['costo_final_unit']))),
                    Text(
                      'costo ${usdCompra(aNum(c['costo_unit']))}'
                      '${aNum(c['gasto_fijo_unit']) > 0 ? ' + ${usdCompra(aNum(c['gasto_fijo_unit']))} fijos' : ''}'
                      '${aNum(c['gasto_adicional_unit']) > 0 ? ' + ${usdCompra(aNum(c['gasto_adicional_unit']))} de gastos adicionales' : ''}'
                      '${aNum(c['pronto_pago']) > 0.004 ? ' · ya con el pronto pago' : ''}',
                      style: const TextStyle(fontSize: 12.5),
                    ),
                  ],
                ),
        ),
      ),
    ];
  }

  Widget _pie() {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: pal.borde))),
      child: Row(
        children: [
          OutlinedButton(
            onPressed: _quitar,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 48),
              foregroundColor: pal.oscuro(_rojo),
              side: BorderSide(color: pal.oscuro(_rojoBorde)),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: const Text('Quitar'),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              style: FilledButton.styleFrom(minimumSize: const Size(0, 48), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
              child: const Text('Listo'),
            ),
          ),
        ],
      ),
    );
  }
}

/// Cambiar el proveedor o agregar un producto (`abrirBuscador` de la web): al menos 2 letras, con espera; una respuesta
/// vieja no pisa a la nueva. Un producto elegido vuelve con su posición en la compra.
class _Buscador extends StatefulWidget {
  const _Buscador({required this.e, required this.tipo});

  final CompraTelefonoEstado e;

  /// `proveedor` o `producto`.
  final String tipo;

  @override
  State<_Buscador> createState() => _BuscadorState();
}

class _BuscadorState extends State<_Buscador> {
  final _q = TextEditingController();
  Timer? _espera;
  int _vez = 0;
  List<Map<String, dynamic>> _res = const [];
  String? _mensaje;
  bool _buscando = false;
  bool _agregando = false;

  bool get _proveedor => widget.tipo == 'proveedor';

  @override
  void dispose() {
    _espera?.cancel();
    _q.dispose();
    super.dispose();
  }

  void _escrito(String v) {
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 300), () => _buscar(v));
  }

  Future<void> _buscar(String v) async {
    final mia = ++_vez;
    final q = v.trim();
    if (q.length < 2) {
      setState(() {
        _res = const [];
        _mensaje = null;
        _buscando = false;
      });
      return;
    }
    setState(() {
      _buscando = true;
      _mensaje = null;
    });
    try {
      final r = await widget.e.buscar(widget.tipo, q);
      if (!mounted || mia != _vez) return;
      setState(() {
        _res = r;
        _buscando = false;
        _mensaje = r.isEmpty ? 'No se encontró nada con «$q».' : null;
      });
    } on ApiError catch (e) {
      if (!mounted || mia != _vez) return;
      setState(() {
        _res = const [];
        _buscando = false;
        _mensaje = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje;
      });
    }
  }

  Future<void> _elegir(Map<String, dynamic> x) async {
    if (_agregando) return;
    if (_proveedor) {
      widget.e.elegirProveedor(x);
      Navigator.of(context).pop();
      return;
    }
    if (widget.e.yaEsta(x)) {
      setState(() => _mensaje = 'Ese producto ya está en la compra: tócalo para cambiarlo.');
      return;
    }
    setState(() {
      _agregando = true;
      _mensaje = 'Un momento…';
    });
    try {
      final i = await widget.e.agregarProducto(x);
      if (mounted) Navigator.of(context).pop(i);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _agregando = false;
        _mensaje = e.sinRed ? '${e.avisoCorto}: no se agregó.' : e.mensaje;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tienda = aTexto(widget.e.solicitud['tienda']);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.8,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 6, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_proveedor ? 'Cambiar el proveedor' : 'Agregar un producto', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.tinta)),
                        Text(_proveedor ? 'Por nombre, empresa o código' : 'Por nombre o código, de los de ${tienda.isEmpty ? 'la tienda' : tienda}',
                            style: TextStyle(fontSize: 12.5, color: pal.gris)),
                      ],
                    ),
                  ),
                  IconButton(tooltip: 'Cerrar', onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close_rounded)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
              child: TextField(
                controller: _q,
                autofocus: true,
                textInputAction: TextInputAction.search,
                onChanged: _escrito,
                onSubmitted: _buscar,
                decoration: _decoracion(pista: '🔎 Escribe al menos 2 letras'),
              ),
            ),
            if (_buscando) const LinearProgressIndicator(minHeight: 2),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 20),
                children: [
                  if (_mensaje case final m?)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Text(m, textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: pal.gris)),
                    ),
                  for (var k = 0; k < _res.length; k++)
                    InkWell(
                      onTap: () => _elegir(_res[k]),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 56),
                        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
                        decoration: BoxDecoration(border: k == 0 ? null : Border(top: BorderSide(color: pal.borde))),
                        child: Row(
                          children: [
                            if (!_proveedor) ...[
                              _FotoProducto(aTexto(_res[k]['foto']), lado: 40),
                              const SizedBox(width: 10),
                            ],
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(aTexto(_res[k]['nombre']), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.tinta)),
                                  Text(_subDe(_res[k]), style: TextStyle(fontSize: 12.5, color: pal.gris)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _subDe(Map<String, dynamic> x) {
    if (!_proveedor) return aTexto(x['sku']);
    if (aTexto(x['empresa']).isNotEmpty) return aTexto(x['empresa']);
    return x['plazo'] != null ? 'Plazo ${aInt(x['plazo'])} días' : 'Sin plazo';
  }
}
