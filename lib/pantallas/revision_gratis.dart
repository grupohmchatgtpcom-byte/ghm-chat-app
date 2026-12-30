import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../api/borradores.dart';
import '../api/revision_gratis_offline.dart';
import '../estado/app_estado.dart';
import '../estado/revision_gratis_estado.dart';
import '../modelos/fichas.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/camara.dart';
import '../ui/checkin_piezas.dart';
import '../ui/ficha_comun.dart';
import 'visor_imagenes.dart';

// «Revisión gratis» del ⊞ (app 0.9.22, 5 nov 2026), la herramienta del mecánico de `chat/revision_gratis.blade.php`: pide la
// cédula, trae la ficha del cliente y hace el cambio de aceite y la revisión. Son los MISMOS métodos de la web con el token
// (`RevisionGratisController`); el inicio, de `Api\RevisionGratisAppController`. El portal del cliente no va en la app.
//
// Desde la 0.9.27 (6-7 nov 2026, como la web): la tienda se elige al entrar y con ella vienen sus preguntas (`plantillas`) y sus
// clientes (solo quien compró ahí, `compra_aqui`); la ficha trae su historial de compras; quien puede, cambia las preguntas de
// cada tienda; el filtro va por su referencia (Millard, Wix, Web) y el tipo de aceite admite «Otro». La cédula se escribe con
// un teclado propio, grande, como la web.

const _verde = Color(0xFF15803D);
const _ambar = Color(0xFFB45309);
const _rojo = Color(0xFFB91C1C);
const _rutaInicio = 'revision_inicio';
const _lado = 1600;
const _calidad = 72;

const nombresDeEstado = {estadoBien: 'Bien', estadoAtencion: 'Atención', estadoCambiar: 'Cambiar'};

Color colorDeEstado(String e) => switch (e) {
      estadoBien => _verde,
      estadoAtencion => _ambar,
      estadoCambiar => _rojo,
      _ => pal.gris,
    };

/// El color de cuándo le toca el próximo cambio: `al_dia`, `pronto` o `vencido` (`Ficha::proximo`).
Color colorDeProximo(String e) => switch (e) {
      'vencido' => _rojo,
      'pronto' => _ambar,
      _ => _verde,
    };

String _textoDe(ApiError e) => e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje;

/// Abre la herramienta. La misma entrada para el ⊞ y para «Nueva revisión» del panel.
Future<void> abrirRevisionGratis(BuildContext context, {required Api api}) {
  final app = context.read<AppEstado?>();
  return Navigator.of(context).push<void>(MaterialPageRoute<void>(
    settings: const RouteSettings(name: _rutaInicio),
    builder: (_) => RevisionInicioPantalla(api: api, local: app?.local, miId: app?.arranque?.usuarioId ?? 0),
  ));
}

/// Lo que comparten las pantallas de la herramienta.
class SesionRevision {
  SesionRevision({required this.api, required this.catalogo, this.local, this.miId = 0}) {
    final u = catalogo.ubicaciones;
    if (u.length == 1) tienda = aInt(u.first['id']);
  }

  final Api api;
  final CatalogoRevision catalogo;
  final AlmacenLocal? local;
  final int miId;

  /// La tienda donde se trabaja: se elige al entrar (6 nov 2026) y de ella salen las preguntas y los clientes. Con una sola,
  /// es esa. Un mecánico suele estar siempre en la misma: se recuerda en el teléfono.
  int tienda = 0;

  String get _claveTienda => 'u${miId}_revision_tienda';

  Borrador? nuevoBorrador() => local == null || miId <= 0 ? null : Borrador(local, clave: 'u${miId}_borrador_revision_gratis', vigencia: const Duration(days: 3));

  bool _esMia(int id) => catalogo.ubicaciones.any((u) => aInt(u['id']) == id);

  Future<void> leerTienda() async {
    if (tienda != 0 || local == null || miId <= 0) return;
    final g = aInt(await local!.leer(_claveTienda));
    if (_esMia(g)) tienda = g;
  }

  Future<void> elegirTienda(int id) async {
    if (!_esMia(id)) return;
    tienda = id;
    if (local != null && miId > 0) await local!.guardar(_claveTienda, '$id');
  }

  String nombreTienda(int id) => txt(catalogo.ubicaciones.where((u) => aInt(u['id']) == id).firstOrNull ?? const <String, dynamic>{}, 'nombre');

  /// Cada foto se sube al tomarla; si no hay señal en la fosa del taller, se optimiza y guarda en disco (`local:...`)
  /// para subirla automáticamente antes de registrar el carro o la revisión.
  Future<({String ref, String url})> subirFoto(String ruta) async {
    try {
      final r = exigirExito(
        await api.subir('/revision-gratis/foto', campos: const {}, archivo: File(ruta), nombre: 'foto.jpg', campoArchivo: 'foto'),
      );
      return (ref: aTexto(r['ref']), url: aTexto(r['url']));
    } on ApiError catch (e) {
      if (e.sinRed) {
        return RevisionGratisOffline.guardarFotoLocal(ruta, usuarioId: miId);
      }
      rethrow;
    }
  }
}

/// Elegir la tienda: una hoja con las del mecánico. Devuelve su id, o null si se cerró.
Future<int?> elegirTiendaDeRevision(BuildContext context, List<Map<String, dynamic>> ubicaciones, int actual) {
  return showModalBottomSheet<int>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: pal.tarjeta,
    builder: (c) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.7),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 2),
              child: Text('¿En qué tienda estás?', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.tinta)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Text('Las preguntas y los clientes son los de esa tienda.', style: TextStyle(fontSize: 13, color: pal.gris)),
            ),
            for (final u in ubicaciones)
              ListTile(
                key: ValueKey('rv_tienda_${aInt(u['id'])}'),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                leading: Icon(Icons.storefront_outlined, color: aInt(u['id']) == actual ? pal.oscuro(_verde) : pal.gris),
                title: Text(txt(u, 'nombre'), style: TextStyle(fontWeight: aInt(u['id']) == actual ? FontWeight.w800 : FontWeight.w600, color: pal.tinta)),
                trailing: aInt(u['id']) == actual ? Icon(Icons.check_rounded, color: pal.oscuro(_verde)) : null,
                onTap: () => Navigator.of(c).pop(aInt(u['id'])),
              ),
          ],
        ),
      ),
    ),
  );
}

/// El botón grande de abajo.
class _Pie extends StatelessWidget {
  const _Pie({required this.hijos});

  final List<Widget> hijos;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: pal.tarjeta,
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Row(children: [for (var i = 0; i < hijos.length; i++) ...[if (i > 0) const SizedBox(width: 8), Expanded(child: hijos[i])]]),
        ),
      ),
    );
  }
}

Widget _botonPrincipal({required Key clave, required String texto, required VoidCallback? alTocar}) => FilledButton(
      key: clave,
      onPressed: alTocar,
      style: FilledButton.styleFrom(minimumSize: const Size(0, 48), backgroundColor: _verde, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
      child: Text(texto, style: const TextStyle(fontWeight: FontWeight.w800)),
    );

Widget _chips(List<String> opciones, String elegido, void Function(String) alElegir) => Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [for (final o in opciones) ChoiceChip(key: ValueKey('rv_chip_$o'), label: Text(o), selected: o == elegido, onSelected: (_) => alElegir(o))],
    );

Widget _fotoCarro(String url, {double ancho = 76, double alto = 58}) => ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: url.isEmpty
          ? Container(width: ancho, height: alto, color: pal.superficie, child: Icon(Icons.directions_car_rounded, color: pal.gris))
          : RevisionGratisOffline.esFotoLocal(url)
              ? Image.file(
                  RevisionGratisOffline.archivoFotoLocal(url),
                  width: ancho,
                  height: alto,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) =>
                      Container(width: ancho, height: alto, color: pal.superficie, child: Icon(Icons.directions_car_rounded, color: pal.gris)),
                )
              : FotoDeRed(urlDelSitio(url), ancho: ancho, alto: alto),
    );

/// Cuántos puntos pidieron atención o cambio.
List<Widget> pastillasDePuntos(Map<String, dynamic> v) => [
      if (aInt(v['cambiar']) > 0) Pastilla('${aInt(v['cambiar'])} por cambiar', fondo: const Color(0xFFFEE2E2), letra: _rojo),
      if (aInt(v['atencion']) > 0) Pastilla('${aInt(v['atencion'])} atención', fondo: const Color(0xFFFEF3C7), letra: _ambar),
    ];

/// El semáforo de una visita: cada zona con el peor estado de sus puntos, que viene hecho en `zonas` (`Puntos::zonas`).
class ZonasDeRevision extends StatelessWidget {
  const ZonasDeRevision({super.key, required this.zonas});

  final List<Map<String, dynamic>> zonas;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final z in zonas)
          BloqueCheckin(
            titulo: txt(z, 'titulo'),
            lado: Text(nombresDeEstado[txt(z, 'estado')] ?? 'Sin revisar', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: colorDeEstado(txt(z, 'estado')))),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [for (final p in aListaDeMapas(z['puntos']).where((p) => txt(p, 'estado').isNotEmpty)) _PuntoVisto(p: p)],
            ),
          ),
      ],
    );
  }
}

class _PuntoVisto extends StatelessWidget {
  const _PuntoVisto({required this.p});

  final Map<String, dynamic> p;

  @override
  Widget build(BuildContext context) {
    final foto = txt(p, 'foto');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.only(top: 5), child: Icon(Icons.circle, size: 10, color: colorDeEstado(txt(p, 'estado')))),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(txt(p, 'titulo'), style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.tinta)),
                if (txt(p, 'nota').isNotEmpty) Text(txt(p, 'nota'), style: TextStyle(fontSize: 12.5, color: pal.gris)),
              ],
            ),
          ),
          if (foto.isNotEmpty)
            InkWell(
              onTap: () => verImagenes(
                context,
                [
                  RevisionGratisOffline.esFotoLocal(foto)
                      ? FileImage(RevisionGratisOffline.archivoFotoLocal(foto))
                      : NetworkImage(urlDelSitio(foto)),
                ],
                titulo: txt(p, 'titulo'),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: RevisionGratisOffline.esFotoLocal(foto)
                    ? Image.file(
                        RevisionGratisOffline.archivoFotoLocal(foto),
                        width: 52,
                        height: 52,
                        fit: BoxFit.cover,
                      )
                    : FotoDeRed(urlDelSitio(foto), ancho: 52, alto: 52),
              ),
            ),
        ],
      ),
    );
  }
}

/// El inicio: la tienda, la cédula con su teclado, la revisión sin terminar y lo de hoy.
class RevisionInicioPantalla extends StatefulWidget {
  const RevisionInicioPantalla({super.key, required this.api, this.local, this.miId = 0});

  final Api api;
  final AlmacenLocal? local;
  final int miId;

  @override
  State<RevisionInicioPantalla> createState() => _RevisionInicioPantallaState();
}

class _RevisionInicioPantallaState extends State<RevisionInicioPantalla> {
  /// La cédula que se va escribiendo: solo dígitos, sin cero delante (`conTecla`).
  String _num = '';
  SesionRevision? _s;
  String? _error;
  bool _buscando = false;
  List<Map<String, dynamic>> _hoy = const [];
  Map<String, dynamic>? _borrador;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _aplicarInicioRespuesta(Map<String, dynamic> r) async {
    var s = _s;
    if (s == null) {
      s = SesionRevision(api: widget.api, catalogo: CatalogoRevision(r), local: widget.local, miId: widget.miId);
      await s.leerTienda();
    } else {
      // Las preguntas pudieron cambiar mientras tanto (el editor, u otra persona).
      s.catalogo.plantillas = aListaDeMapas(r['plantillas']);
    }
    final b = await s.nuevoBorrador()?.leer();
    if (!mounted) return;
    setState(() {
      _s = s;
      _hoy = aListaDeMapas(r['hoy']);
      _borrador = b;
    });
  }

  Future<void> _cargar() async {
    setState(() => _error = null);
    if (_s == null) {
      final cache = await widget.api.leerCache('/revision-gratis/inicio');
      if (cache != null && mounted && _s == null) {
        await _aplicarInicioRespuesta(cache);
      }
    }
    try {
      final r = exigirExito(await widget.api.get('/revision-gratis/inicio'));
      await _aplicarInicioRespuesta(r);
    } on ApiError catch (e) {
      if (mounted && _s == null) setState(() => _error = _textoDe(e));
    }
  }

  void _tecla(String t) {
    HapticFeedback.selectionClick();
    setState(() => _num = conTecla(_num, t));
  }

  void _vaciar() {
    HapticFeedback.mediumImpact();
    setState(() => _num = '');
  }

  /// Pegar lo copiado (un WhatsApp con «V-27.941.664»): se queda con los dígitos.
  Future<void> _pegar() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    final c = cedulaPegada(d?.text ?? '');
    if (!mounted) return;
    if (c.isEmpty) {
      avisoCorto(context, 'No hay una cédula copiada.', mal: true);
      return;
    }
    setState(() => _num = c);
  }

  Future<void> _elegirTienda() async {
    final s = _s;
    if (s == null) return;
    final t = await elegirTiendaDeRevision(context, s.catalogo.ubicaciones, s.tienda);
    if (t == null || !mounted) return;
    await s.elegirTienda(t);
    if (mounted) setState(() {});
  }

  Future<void> _buscar([String? cedula]) async {
    final s = _s;
    if (s == null || _buscando) return;
    if (s.tienda == 0) {
      avisoCorto(context, 'Elige la tienda donde estás.', mal: true);
      return;
    }
    final c = limpiarCedula(cedula ?? _num);
    if (c.length < cedulaMinima) {
      avisoCorto(context, c.isEmpty ? 'Escribe la cédula del cliente.' : 'Escribe la cédula completa.', mal: true);
      return;
    }
    setState(() => _buscando = true);
    try {
      var datos = exigirExito(await s.api.get('/revision-gratis/ficha', query: {'cedula': c, 'location_id': '${s.tienda}'}));
      if (!mounted) return;
      setState(() => _buscando = false);
      // Sin nombre: o no compró en esta tienda (se le busca por su teléfono, `compra_aqui` falso), o su ficha no lo trae y se
      // escribe. El cliente nace de verdad con su primer carro.
      if (txt(aMapa(datos['cliente']), 'nombre').isEmpty) {
        final nuevo = await Navigator.of(context).push<Map<String, dynamic>>(MaterialPageRoute(
          builder: (_) => RevisionClientePantalla(sesion: s, cliente: aMapa(datos['cliente']), sinCompra: datos['compra_aqui'] == false),
        ));
        if (nuevo == null || !mounted) return;
        datos = nuevo;
      }
      await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => RevisionFichaPantalla(sesion: s, datos: datos)));
      if (!mounted) return;
      setState(() => _num = '');
      _cargar();
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _buscando = false);
      avisoCorto(context, _textoDe(e), mal: true);
    }
  }

  Future<void> _seguirBorrador() async {
    final s = _s;
    final b = _borrador;
    if (s == null || b == null) return;
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => RevisionNuevaPantalla(
        sesion: s,
        cliente: aMapa(b['cliente']),
        carro: aMapa(b['carro']),
        revision: RevisionNueva.desdeBorrador(aMapa(b['revision'])),
        paso: aInt(b['paso']),
      ),
    ));
    if (mounted) _cargar();
  }

  Future<void> _soltarBorrador() async {
    await _s?.nuevoBorrador()?.descartar();
    if (mounted) setState(() => _borrador = null);
  }

  Future<void> _abrirPlantilla() async {
    final s = _s;
    if (s == null) return;
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => PlantillaRevisionPantalla(
        api: s.api,
        ubicaciones: s.catalogo.ubicaciones,
        tienda: s.tienda,
        alGuardar: (p) => s.catalogo.plantillas = p,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    final b = _borrador;
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(
        title: const Text('🔧 Revisión gratis'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: Center(child: BotonObservacionCheckin(api: widget.api)),
          ),
        ],
      ),
      body: s == null
          ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                if (s.catalogo.ubicaciones.length > 1) _BotonTienda(nombre: s.nombreTienda(s.tienda), alTocar: _elegirTienda),
                PantallaCedula(numero: _num, alBorrar: _vaciar, alPegar: _pegar),
                if (b != null)
                  BloqueCheckin(
                    titulo: 'Revisión sin terminar',
                    child: Row(
                      children: [
                        Expanded(child: Text(txt(aMapa(b['carro']), 'titulo'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta))),
                        TextButton(key: const ValueKey('rv_soltar'), onPressed: _soltarBorrador, child: const Text('Descartar')),
                        FilledButton(key: const ValueKey('rv_retomar'), onPressed: _seguirBorrador, child: const Text('Seguir')),
                      ],
                    ),
                  ),
                if (_hoy.isNotEmpty)
                  BloqueCheckin(
                    titulo: 'Hoy',
                    child: Column(
                      children: [
                        for (final x in _hoy)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: _fotoCarro(txt(x, 'foto'), ancho: 52, alto: 42),
                            title: Text(txt(x, 'carro'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta)),
                            subtitle: Text('${txt(x, 'cliente')} · ${txt(x, 'hora')}', style: TextStyle(fontSize: 12.5, color: pal.gris)),
                            trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: pastillasDePuntos(x)),
                            onTap: () => _buscar(txt(x, 'cedula')),
                          ),
                      ],
                    ),
                  ),
                if (s.catalogo.puedePlantilla)
                  Material(
                    color: pal.tarjeta,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: pal.borde)),
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      key: const ValueKey('rv_plantilla'),
                      leading: Icon(Icons.edit_note_rounded, color: pal.oscuro(_verde)),
                      title: Text('Preguntas de la revisión', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.tinta)),
                      subtitle: Text('Agregar, cambiar y ordenar', style: TextStyle(fontSize: 12.5, color: pal.gris)),
                      trailing: Icon(Icons.chevron_right_rounded, color: pal.gris),
                      onTap: _abrirPlantilla,
                    ),
                  ),
              ],
            ),
      bottomNavigationBar: s == null
          ? null
          : TecladoCedula(alTecla: _tecla, alVaciar: _vaciar, alBuscar: _buscar, listo: _num.length >= cedulaMinima && s.tienda != 0, buscando: _buscando),
    );
  }
}

/// La tienda donde se trabaja, arriba de todo: se ve siempre cuál es, y se cambia con un toque.
class _BotonTienda extends StatelessWidget {
  const _BotonTienda({required this.nombre, required this.alTocar});

  final String nombre;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final falta = nombre.isEmpty;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: pal.tarjeta,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: falta ? _ambar : pal.borde, width: falta ? 1.6 : 1)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const ValueKey('rv_tienda'),
          onTap: alTocar,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
            child: Row(
              children: [
                Icon(Icons.storefront_rounded, color: falta ? _ambar : pal.oscuro(_verde)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Tienda', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: pal.gris)),
                      Text(falta ? 'Elige dónde estás' : nombre,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: falta ? _ambar : pal.tinta)),
                    ],
                  ),
                ),
                Icon(Icons.expand_more_rounded, color: pal.gris),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// La cédula que se escribe, en grande y con sus puntos (27.941.664), para leerla de un vistazo al sol. Mantenerla apretada
/// pega lo copiado; con algo escrito, la ✕ la borra.
class PantallaCedula extends StatelessWidget {
  const PantallaCedula({super.key, required this.numero, required this.alBorrar, required this.alPegar});

  final String numero;
  final VoidCallback alBorrar;
  final VoidCallback alPegar;

  @override
  Widget build(BuildContext context) {
    final vacio = numero.isEmpty;
    return Container(
      key: const ValueKey('rv_cedula'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(16, 12, 6, 12),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(18), border: Border.all(color: pal.borde)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('¿Cuál es la cédula del cliente?', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.gris)),
          const SizedBox(height: 2),
          Row(
            children: [
              Expanded(
                child: Semantics(
                  label: vacio ? 'Cédula del cliente, sin escribir' : 'Cédula ${cedulaLegible(numero)}',
                  liveRegion: true,
                  excludeSemantics: true,
                  child: GestureDetector(
                    onLongPress: alPegar,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        vacio ? 'Cédula' : cedulaLegible(numero),
                        key: const ValueKey('rv_cedula_txt'),
                        style: TextStyle(
                          fontSize: 40,
                          height: 1.15,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,
                          color: vacio ? pal.gris2 : pal.tinta,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (vacio)
                TextButton.icon(key: const ValueKey('rv_pegar'), onPressed: alPegar, icon: const Icon(Icons.content_paste_rounded, size: 18), label: const Text('Pegar'))
              else
                IconButton(key: const ValueKey('rv_cedula_borrar'), tooltip: 'Borrar la cédula', onPressed: alBorrar, icon: Icon(Icons.cancel_rounded, color: pal.gris2, size: 26)),
            ],
          ),
          Text('Solo los números: la V o la E no hacen falta.', style: TextStyle(fontSize: 12, color: pal.gris)),
        ],
      ),
    );
  }
}

/// El teclado de la cédula, abajo y al alcance del pulgar (7 nov 2026, como el de la web): teclas grandes, ⌫ (mantenerla
/// borra todo) y la lupa, que se enciende con la cédula completa y la tienda elegida.
class TecladoCedula extends StatelessWidget {
  const TecladoCedula({super.key, required this.alTecla, required this.alVaciar, required this.alBuscar, required this.listo, this.buscando = false});

  final void Function(String) alTecla;
  final VoidCallback alVaciar;
  final VoidCallback alBuscar;
  final bool listo;
  final bool buscando;

  @override
  Widget build(BuildContext context) {
    Widget fila(List<Widget> h) => Row(children: [for (var i = 0; i < h.length; i++) ...[if (i > 0) const SizedBox(width: 8), Expanded(child: h[i])]]);
    Widget n(String d) => _Tecla(
          clave: 'rv_tecla_$d',
          etiqueta: d,
          alTocar: () => alTecla(d),
          child: Text(d, style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
        );
    return Material(
      color: pal.tarjeta,
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              fila([n('1'), n('2'), n('3')]),
              const SizedBox(height: 8),
              fila([n('4'), n('5'), n('6')]),
              const SizedBox(height: 8),
              fila([n('7'), n('8'), n('9')]),
              const SizedBox(height: 8),
              fila([
                _Tecla(
                  clave: 'rv_tecla_borrar',
                  etiqueta: 'Borrar',
                  alTocar: () => alTecla('borrar'),
                  alMantener: alVaciar,
                  child: Icon(Icons.backspace_outlined, size: 26, color: pal.tinta),
                ),
                n('0'),
                _Tecla(
                  clave: 'rv_buscar',
                  etiqueta: 'Buscar',
                  alTocar: buscando ? null : alBuscar,
                  fondo: listo ? _verde : _verde.withValues(alpha: 0.4),
                  child: buscando
                      ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.6, color: Colors.white))
                      : const Icon(Icons.search_rounded, size: 30, color: Colors.white),
                ),
              ]),
            ],
          ),
        ),
      ),
    );
  }
}

/// Una tecla: se hunde un poco al apretarla (110 ms) y vibra en la mano; sin más animación, que se toca cientos de veces.
class _Tecla extends StatefulWidget {
  const _Tecla({required this.clave, required this.etiqueta, required this.alTocar, required this.child, this.alMantener, this.fondo});

  final String clave;
  final String etiqueta;
  final VoidCallback? alTocar;
  final VoidCallback? alMantener;
  final Widget child;
  final Color? fondo;

  @override
  State<_Tecla> createState() => _TeclaState();
}

class _TeclaState extends State<_Tecla> {
  bool _abajo = false;

  @override
  Widget build(BuildContext context) {
    final radio = BorderRadius.circular(16);
    return Semantics(
      button: true,
      label: widget.etiqueta,
      excludeSemantics: true,
      child: AnimatedScale(
        scale: _abajo ? 0.95 : 1,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
        child: Material(
          color: widget.fondo ?? pal.superficie,
          borderRadius: radio,
          child: InkWell(
            key: ValueKey(widget.clave),
            borderRadius: radio,
            onTap: widget.alTocar,
            onLongPress: widget.alMantener,
            onHighlightChanged: (v) => setState(() => _abajo = v),
            child: SizedBox(height: 56, child: Center(child: widget.child)),
          ),
        ),
      ),
    );
  }
}

/// Registrar a quien no aparece, o corregirlo. Devuelve `{cliente, vehiculos, compras}`.
///
/// Con [sinCompra] (6 nov 2026: esa cédula no tiene compras en esta tienda) se le busca primero por su teléfono: casi nadie
/// tiene la cédula en su ficha y casi todos tienen teléfono. Sin elegir a uno que compró no se sigue: el servidor lo rechaza.
class RevisionClientePantalla extends StatefulWidget {
  const RevisionClientePantalla({super.key, required this.sesion, required this.cliente, this.editando = false, this.sinCompra = false});

  final SesionRevision sesion;
  final Map<String, dynamic> cliente;
  final bool editando;
  final bool sinCompra;

  @override
  State<RevisionClientePantalla> createState() => _RevisionClientePantallaState();
}

class _RevisionClientePantallaState extends State<RevisionClientePantalla> {
  late final _nombre = TextEditingController(text: txt(widget.cliente, 'nombre'));
  late final _telefono = TextEditingController(text: txt(widget.cliente, 'telefono'));
  late int _contacto = aInt(widget.cliente['contact_id']);

  /// Buscando por el teléfono a quien compró aquí; al elegirlo, se confirman sus datos.
  late bool _porTelefono = widget.sinCompra && !widget.editando;
  Map<String, dynamic>? _compras;
  Timer? _espera;
  List<Map<String, dynamic>> _sugeridos = const [];

  /// Ya se buscó con un número completo: sin resultados se dice, no se queda en blanco.
  bool _busco = false;
  bool _ocupado = false;

  String get _cedula => cedulaLegible(txt(widget.cliente, 'cedula'));

  @override
  void dispose() {
    _espera?.cancel();
    _nombre.dispose();
    _telefono.dispose();
    super.dispose();
  }

  void _alEscribirTelefono(String t) {
    if (!_porTelefono) return;
    _espera?.cancel();
    if (t.replaceAll(RegExp(r'\D'), '').length < 7) {
      if (_sugeridos.isNotEmpty || _busco) {
        setState(() {
          _sugeridos = const [];
          _busco = false;
        });
      }
      return;
    }
    _espera = Timer(const Duration(milliseconds: 400), () async {
      try {
        final r = exigirExito(await widget.sesion.api.get('/revision-gratis/telefono', query: {'telefono': t, 'location_id': '${widget.sesion.tienda}'}));
        if (!mounted) return;
        setState(() {
          _sugeridos = aListaDeMapas(r['clientes']);
          _busco = true;
        });
      } on ApiError catch (e) {
        if (mounted) avisoCorto(context, _textoDe(e), mal: true);
      }
    });
  }

  void _usar(Map<String, dynamic> c) {
    HapticFeedback.selectionClick();
    setState(() {
      _nombre.text = txt(c, 'nombre');
      _telefono.text = txt(c, 'telefono');
      _contacto = aInt(c['contact_id']);
      _compras = aMapa(c['compras']);
      _sugeridos = const [];
      _porTelefono = false;
    });
  }

  Future<void> _seguir() async {
    final nombre = _nombre.text.trim();
    if (nombre.length < 3) {
      avisoCorto(context, 'Escribe el nombre del cliente.', mal: true);
      return;
    }
    final c = {...widget.cliente, 'nombre': nombre, 'telefono': _telefono.text.trim(), 'contact_id': _contacto == 0 ? null : _contacto};
    if (!widget.editando) {
      Navigator.of(context).pop(<String, dynamic>{'cliente': c, 'vehiculos': const <dynamic>[], if (_compras != null) 'compras': _compras});
      return;
    }
    setState(() => _ocupado = true);
    try {
      final r = exigirExito(await widget.sesion.api.post('/revision-gratis/cliente', {
        'cedula': txt(c, 'cedula'),
        'nombre': nombre,
        'telefono': _telefono.text.trim(),
        if (_contacto != 0) 'contact_id': '$_contacto',
        if (widget.sesion.tienda != 0) 'location_id': '${widget.sesion.tienda}',
      }));
      if (mounted) Navigator.of(context).pop(r);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _ocupado = false);
      avisoCorto(context, _textoDe(e), mal: true);
    }
  }

  Widget _buscarPorTelefono() {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        BloqueCheckin(
          titulo: 'Esa cédula no tiene compras aquí',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Cédula $_cedula. Búscalo por su teléfono: la revisión es para quien compró en esta tienda.', style: TextStyle(fontSize: 13.5, height: 1.35, color: pal.tinta2)),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey('rv_telefono'),
                controller: _telefono,
                autofocus: true,
                keyboardType: TextInputType.phone,
                maxLength: 30,
                onChanged: _alEscribirTelefono,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                decoration: decoracionCheckin('Teléfono del cliente'),
              ),
            ],
          ),
        ),
        if (_sugeridos.isNotEmpty)
          BloqueCheckin(
            titulo: '¿Es alguno de estos clientes?',
            child: Column(
              children: [
                for (final c in _sugeridos)
                  ListTile(
                    key: ValueKey('rv_sugerido_${aInt(c['contact_id'])}'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(txt(c, 'nombre'), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.tinta)),
                    subtitle: Text(_conCompra(c), style: TextStyle(fontSize: 12.5, color: pal.gris)),
                    trailing: Text('Es este', style: TextStyle(fontWeight: FontWeight.w800, color: pal.oscuro(_verde))),
                    onTap: () => _usar(c),
                  ),
              ],
            ),
          )
        else if (_busco)
          Container(
            key: const ValueKey('rv_sin_resultados'),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(14), border: Border.all(color: pal.borde)),
            child: Column(
              children: [
                Text('Nadie con ese teléfono compró aquí', textAlign: TextAlign.center, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta)),
                const SizedBox(height: 4),
                Text('Revisa el número. Sin una compra en esta tienda no se puede registrar.', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: pal.gris)),
              ],
            ),
          ),
      ],
    );
  }

  /// «0414… · compró el 3 nov 2026»: su última compra, para reconocerlo.
  static String _conCompra(Map<String, dynamic> c) {
    final u = aListaDeMapas(aMapa(c['compras'])['filas']).firstOrNull;
    return [txt(c, 'telefono'), if (u != null) 'compró el ${txt(u, 'fecha')}'].where((x) => x.isNotEmpty).join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    if (_porTelefono) {
      return Scaffold(
        backgroundColor: pal.pantalla(pal.superficie),
        appBar: AppBar(title: const Text('Buscar cliente')),
        body: _buscarPorTelefono(),
      );
    }
    final ultima = aListaDeMapas(_compras?['filas']).firstOrNull;
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(title: Text(widget.editando ? 'Corregir el cliente' : 'Cliente nuevo')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          BloqueCheckin(
            titulo: widget.editando ? 'Cédula $_cedula' : 'Confirma sus datos · Cédula $_cedula',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (ultima != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text('Compró aquí el ${txt(ultima, 'fecha')}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.oscuro(_verde))),
                  ),
                TextField(key: const ValueKey('rv_nombre'), controller: _nombre, textCapitalization: TextCapitalization.words, maxLength: 150, decoration: decoracionCheckin('Nombre y apellido')),
                const SizedBox(height: 8),
                TextField(key: const ValueKey('rv_telefono'), controller: _telefono, keyboardType: TextInputType.phone, maxLength: 30, decoration: decoracionCheckin('Teléfono')),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: _Pie(hijos: [_botonPrincipal(clave: const ValueKey('rv_cliente_seguir'), texto: widget.editando ? 'Guardar' : 'Seguir', alTocar: _ocupado ? null : _seguir)]),
    );
  }
}

/// La ficha del cliente y sus carros.
class RevisionFichaPantalla extends StatefulWidget {
  const RevisionFichaPantalla({super.key, required this.sesion, required this.datos});

  final SesionRevision sesion;
  final Map<String, dynamic> datos;

  @override
  State<RevisionFichaPantalla> createState() => _RevisionFichaPantallaState();
}

class _RevisionFichaPantallaState extends State<RevisionFichaPantalla> {
  late Map<String, dynamic> _cliente = aMapa(widget.datos['cliente']);
  late List<Map<String, dynamic>> _vehiculos = aListaDeMapas(widget.datos['vehiculos']);

  /// Lo que compró en esta tienda (`Compras::historial`): fecha y productos, sin montos.
  late Map<String, dynamic> _compras = aMapa(widget.datos['compras']);

  void _poner(Map<String, dynamic> r) {
    setState(() {
      _cliente = aMapa(r['cliente']);
      _vehiculos = aListaDeMapas(r['vehiculos']);
      if (r.containsKey('compras')) _compras = aMapa(r['compras']);
    });
  }

  Future<void> _refrescar() async {
    try {
      final r = exigirExito(await widget.sesion.api.get('/revision-gratis/ficha', query: {'cedula': txt(_cliente, 'cedula'), 'location_id': '${widget.sesion.tienda}'}));
      if (mounted && aListaDeMapas(r['vehiculos']).isNotEmpty) _poner(r);
    } on ApiError {
      // Se queda lo que ya se ve.
    }
  }

  Future<void> _editar() async {
    final r = await Navigator.of(context).push<Map<String, dynamic>>(MaterialPageRoute(builder: (_) => RevisionClientePantalla(sesion: widget.sesion, cliente: _cliente, editando: true)));
    if (r != null && mounted) _poner(r);
  }

  Future<void> _nuevoCarro() async {
    final r = await Navigator.of(context).push<Map<String, dynamic>>(MaterialPageRoute(builder: (_) => RevisionCarroNuevoPantalla(sesion: widget.sesion, cliente: _cliente)));
    if (r != null && mounted) _poner(r);
  }

  Future<void> _abrir(Map<String, dynamic> v) async {
    await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => RevisionCarroPantalla(sesion: widget.sesion, cliente: _cliente, vehiculo: v)));
    if (mounted) _refrescar();
  }

  @override
  Widget build(BuildContext context) {
    final telefono = txt(_cliente, 'telefono');
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(title: const Text('Ficha del cliente')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          BloqueCheckin(
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(txt(_cliente, 'nombre'), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.tinta)),
                      Text('Cédula ${cedulaLegible(txt(_cliente, 'cedula'))}', style: TextStyle(fontSize: 13, color: pal.gris)),
                      if (telefono.isNotEmpty) Text(telefono, style: TextStyle(fontSize: 13, color: pal.gris)),
                    ],
                  ),
                ),
                if (aInt(_cliente['id']) != 0) TextButton(key: const ValueKey('rv_editar'), onPressed: _editar, child: const Text('Editar')),
              ],
            ),
          ),
          if (aInt(_compras['total']) > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Material(
                color: pal.tarjeta,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: pal.borde)),
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  key: const ValueKey('rv_compras'),
                  leading: Icon(Icons.receipt_long_rounded, color: pal.oscuro(_verde)),
                  title: Text('Historial de compras', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.tinta)),
                  subtitle: Text(_resumenCompras(_compras), style: TextStyle(fontSize: 12.5, color: pal.gris)),
                  trailing: Icon(Icons.chevron_right_rounded, color: pal.gris),
                  onTap: () => verComprasDelCliente(context, _compras),
                ),
              ),
            ),
          if (_vehiculos.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text('Todavía no tiene carro. Créaselo con su modelo, su año y una foto frontal.', textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: pal.gris)),
            ),
          for (final v in _vehiculos) _TarjetaCarro(v: v, alTocar: () => _abrir(v)),
        ],
      ),
      bottomNavigationBar: _Pie(hijos: [_botonPrincipal(clave: const ValueKey('rv_agregar_carro'), texto: '＋ Agregar carro', alTocar: _nuevoCarro)]),
    );
  }
}

/// «12 compras · última 3 nov 2026».
String _resumenCompras(Map<String, dynamic> compras) {
  final n = aInt(compras['total']);
  final u = aListaDeMapas(compras['filas']).firstOrNull;
  return '$n ${n == 1 ? 'compra' : 'compras'}${u == null ? '' : ' · última ${txt(u, 'fecha')}'}';
}

/// El historial de compras en una hoja, como «Historial de compras» de la web.
Future<void> verComprasDelCliente(BuildContext context, Map<String, dynamic> compras) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: pal.tarjeta,
    builder: (c) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.85),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
          children: [
            Text('Historial de compras', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.tinta)),
            const SizedBox(height: 8),
            ComprasDelCliente(compras: compras),
          ],
        ),
      ),
    ),
  );
}

/// Lo que compró (`Compras::historial`: `{total, filas: [{fecha, tienda, lineas: [{nombre, cantidad}], mas}]}`), sin montos.
/// Con [tope] se ven esas y el resto al pedirlo (`RevisionFicha.compras` de la web).
class ComprasDelCliente extends StatefulWidget {
  const ComprasDelCliente({super.key, required this.compras, this.tope});

  final Map<String, dynamic> compras;
  final int? tope;

  @override
  State<ComprasDelCliente> createState() => _ComprasDelClienteState();
}

class _ComprasDelClienteState extends State<ComprasDelCliente> {
  bool _todas = false;

  @override
  Widget build(BuildContext context) {
    final filas = aListaDeMapas(widget.compras['filas']);
    if (filas.isEmpty) return Text('Sin compras en esta tienda.', style: TextStyle(fontSize: 13, color: pal.gris));
    final conTienda = filas.any((c) => txt(c, 'tienda') != txt(filas.first, 'tienda'));
    final tope = widget.tope;
    final ver = tope == null || _todas ? filas : filas.take(tope).toList();
    final resto = filas.length - ver.length;
    final total = aInt(widget.compras['total']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < ver.length; i++) ...[if (i > 0) Divider(height: 14, color: pal.borde), _Compra(c: ver[i], conTienda: conTienda)],
        if (resto > 0)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const ValueKey('rv_compras_todas'),
              onPressed: () => setState(() => _todas = true),
              child: Text(resto == 1 ? 'Ver la otra' : 'Ver las otras $resto'),
            ),
          ),
        if (total > filas.length)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('Son las últimas ${filas.length} de $total compras.', style: TextStyle(fontSize: 12, color: pal.gris)),
          ),
      ],
    );
  }
}

class _Compra extends StatelessWidget {
  const _Compra({required this.c, required this.conTienda});

  final Map<String, dynamic> c;
  final bool conTienda;

  @override
  Widget build(BuildContext context) {
    final mas = aInt(c['mas']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(children: [
            TextSpan(text: txt(c, 'fecha'), style: TextStyle(fontWeight: FontWeight.w800, color: pal.tinta)),
            if (conTienda && txt(c, 'tienda').isNotEmpty) TextSpan(text: ' · ${txt(c, 'tienda')}', style: TextStyle(color: pal.gris)),
          ]),
          style: const TextStyle(fontSize: 13.5),
        ),
        const SizedBox(height: 3),
        for (final l in aListaDeMapas(c['lineas']))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 1.5),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 40,
                  child: Text(txt(l, 'cantidad'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
                ),
                Expanded(child: Text(txt(l, 'nombre'), style: TextStyle(fontSize: 13, color: pal.tinta2))),
              ],
            ),
          ),
        if (mas > 0) Text('y $mas ${mas == 1 ? 'producto' : 'productos'} más', style: TextStyle(fontSize: 12, color: pal.gris)),
      ],
    );
  }
}

class _TarjetaCarro extends StatelessWidget {
  const _TarjetaCarro({required this.v, required this.alTocar});

  final Map<String, dynamic> v;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final proximo = aMapa(v['proximo']);
    final revision = aMapa(v['revision']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: pal.tarjeta,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: pal.borde)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('rv_carro_${aInt(v['id'])}'),
          onTap: alTocar,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                _fotoCarro(txt(v, 'foto')),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${txt(v, 'titulo')} ${aInt(v['anio'])}', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.tinta)),
                      Text('${aInt(v['visitas'])} ${aInt(v['visitas']) == 1 ? 'visita' : 'visitas'}', style: TextStyle(fontSize: 12.5, color: pal.gris)),
                      if (txt(proximo, 'texto').isNotEmpty) Text(txt(proximo, 'texto'), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: colorDeProximo(txt(proximo, 'estado')))),
                      if (revision.isNotEmpty) Wrap(spacing: 4, runSpacing: 4, children: pastillasDePuntos(revision)),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: pal.gris),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// El carro nuevo. Devuelve `{cliente, vehiculos, vehiculo}`: el cliente nace con su primer carro.
class RevisionCarroNuevoPantalla extends StatefulWidget {
  const RevisionCarroNuevoPantalla({super.key, required this.sesion, required this.cliente});

  final SesionRevision sesion;
  final Map<String, dynamic> cliente;

  @override
  State<RevisionCarroNuevoPantalla> createState() => _RevisionCarroNuevoPantallaState();
}

class _RevisionCarroNuevoPantallaState extends State<RevisionCarroNuevoPantalla> {
  final _modelo = TextEditingController();
  final _anio = TextEditingController();
  final _otra = TextEditingController();
  String _marca = '';
  bool _esOtra = false;
  /// La de la sesión: se eligió al entrar.
  late final int _tienda = widget.sesion.tienda;
  String _ref = '';
  String _url = '';
  bool _subiendo = false;
  bool _ocupado = false;

  @override
  void dispose() {
    _modelo.dispose();
    _anio.dispose();
    _otra.dispose();
    super.dispose();
  }

  Future<void> _foto(ImageSource fuente) async {
    final x = await pedirFoto(context, fuente, lado: _lado, calidad: _calidad);
    if (x == null || !mounted) return;
    setState(() => _subiendo = true);
    try {
      final f = await widget.sesion.subirFoto(x.path);
      if (!mounted) return;
      setState(() {
        _ref = f.ref;
        _url = f.url;
        _subiendo = false;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _subiendo = false);
      avisoCorto(context, _textoDe(e), mal: true);
    }
  }

  Future<void> _guardar() async {
    final marca = _esOtra ? _otra.text.trim() : _marca;
    final falta = marca.isEmpty
        ? 'Elige la marca del carro.'
        : _modelo.text.trim().isEmpty
            ? 'Escribe el modelo del carro.'
            : _anio.text.trim().length != 4
                ? 'Escribe el año del carro.'
                : _tienda == 0
                    ? 'Elige la tienda donde estás registrando el carro.'
                    : _ref.isEmpty
                        ? 'Falta la foto frontal del carro.'
                        : null;
    if (falta != null) {
      avisoCorto(context, falta, mal: true);
      return;
    }
    setState(() => _ocupado = true);
    final c = widget.cliente;
    final modeloTxt = _modelo.text.trim();
    final anioTxt = _anio.text.trim();
    Map<String, String> armarCampos(String refFoto) => <String, String>{
          'cedula': txt(c, 'cedula'),
          'nombre': txt(c, 'nombre'),
          'telefono': txt(c, 'telefono'),
          if (aInt(c['contact_id']) != 0) 'contact_id': '${aInt(c['contact_id'])}',
          'marca': marca,
          'modelo': modeloTxt,
          'anio': anioTxt,
          'foto': refFoto,
          'location_id': '$_tienda',
        };
    try {
      var refEnviar = _ref;
      if (RevisionGratisOffline.esFotoLocal(refEnviar)) {
        refEnviar = await RevisionGratisOffline.subirFotoDiferida(widget.sesion.api, refEnviar);
        await RevisionGratisOffline.borrarFotoLocalSiPropia(_ref);
        _ref = refEnviar;
      }
      final r = exigirExito(await widget.sesion.api.post('/revision-gratis/vehiculo', armarCampos(refEnviar)));
      if (!mounted) return;
      Navigator.of(context).pop(r);
    } on ApiError catch (e) {
      if (!mounted) return;
      if (e.sinRed) {
        final idTemp = -DateTime.now().millisecondsSinceEpoch;
        final camposProv = armarCampos(_ref);
        ColaRevisionGratisOffline.instancia.registrarCarroProvisional(idTemp, camposProv);
        final carroProv = <String, dynamic>{
          'id': idTemp,
          'titulo': '${marca.toUpperCase()} ${modeloTxt.toUpperCase()}'.trim(),
          'marca': marca.toUpperCase(),
          'modelo': modeloTxt.toUpperCase(),
          'anio': aInt(anioTxt),
          'foto': _url,
          'visitas': 0,
          '_carro_nuevo_campos': camposProv,
        };
        avisoCorto(context, 'Carro preparado sin conexión: se registrará junto con su revisión.');
        Navigator.of(context).pop(<String, dynamic>{
          'cliente': c,
          'vehiculos': [carroProv],
          'vehiculo': carroProv,
        });
        return;
      }
      setState(() => _ocupado = false);
      avisoCorto(context, _textoDe(e), mal: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cat = widget.sesion.catalogo;
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(title: const Text('Crear carro')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          BloqueCheckin(
            titulo: 'Marca',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _chips([...cat.marcasCarro, 'Otra'], _esOtra ? 'Otra' : _marca, (m) {
                  setState(() {
                    _esOtra = m == 'Otra';
                    _marca = _esOtra ? '' : m;
                  });
                }),
                if (_esOtra)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: TextField(key: const ValueKey('rv_marca_otra'), controller: _otra, textCapitalization: TextCapitalization.characters, maxLength: 60, decoration: decoracionCheckin('¿Cuál marca?')),
                  ),
              ],
            ),
          ),
          BloqueCheckin(
            titulo: 'Modelo y año',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(key: const ValueKey('rv_modelo'), controller: _modelo, textCapitalization: TextCapitalization.characters, maxLength: 80, decoration: decoracionCheckin('Corolla, Spark, Hilux…')),
                const SizedBox(height: 8),
                TextField(
                  key: const ValueKey('rv_anio'),
                  controller: _anio,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  maxLength: 4,
                  decoration: decoracionCheckin('2015'),
                ),
              ],
            ),
          ),
          BloqueCheckin(
            titulo: 'Foto frontal completa',
            child: Row(
              children: [
                if (_url.isNotEmpty) ...[_fotoCarro(_url), const SizedBox(width: 10)],
                Expanded(
                  child: OutlinedButton.icon(
                    key: const ValueKey('rv_foto_carro'),
                    onPressed: _subiendo || _ocupado ? null : () => _foto(ImageSource.camera),
                    icon: const Icon(Icons.photo_camera_rounded),
                    label: Text(_subiendo ? 'Subiendo…' : (_url.isEmpty ? 'Tomar foto' : 'Tomar otra')),
                  ),
                ),
                IconButton(tooltip: 'Elegir de la galería', onPressed: _subiendo || _ocupado ? null : () => _foto(ImageSource.gallery), icon: const Icon(Icons.photo_library_rounded)),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: _Pie(hijos: [_botonPrincipal(clave: const ValueKey('rv_guardar_carro'), texto: _ocupado ? 'Guardando…' : 'Guardar carro', alTocar: _ocupado || _subiendo ? null : _guardar)]),
    );
  }
}

class SelectorDeTienda extends StatelessWidget {
  const SelectorDeTienda({super.key, required this.ubicaciones, required this.valor, required this.alCambiar});

  final List<Map<String, dynamic>> ubicaciones;
  final int valor;
  final void Function(int) alCambiar;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<int>(
      key: const ValueKey('rv_tienda'),
      initialValue: valor == 0 ? null : valor,
      isExpanded: true,
      decoration: decoracionCheckin('Elige la tienda'),
      items: [for (final u in ubicaciones) DropdownMenuItem(value: aInt(u['id']), child: Text(txt(u, 'nombre'), overflow: TextOverflow.ellipsis))],
      onChanged: (t) {
        if (t != null) alCambiar(t);
      },
    );
  }
}

/// La ficha del carro: cuándo le toca y sus visitas.
class RevisionCarroPantalla extends StatefulWidget {
  const RevisionCarroPantalla({super.key, required this.sesion, required this.cliente, required this.vehiculo});

  final SesionRevision sesion;
  final Map<String, dynamic> cliente;
  final Map<String, dynamic> vehiculo;

  @override
  State<RevisionCarroPantalla> createState() => _RevisionCarroPantallaState();
}

class _RevisionCarroPantallaState extends State<RevisionCarroPantalla> {
  late Map<String, dynamic> _v = widget.vehiculo;
  List<Map<String, dynamic>>? _visitas;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    final vid = aInt(widget.vehiculo['id']);
    if (vid <= 0) {
      setState(() {
        _error = null;
        _visitas = const [];
      });
      return;
    }
    setState(() => _error = null);
    try {
      final r = exigirExito(await widget.sesion.api.get('/revision-gratis/carro/$vid'));
      if (!mounted) return;
      setState(() {
        _v = aMapa(r['vehiculo']);
        _visitas = aListaDeMapas(r['visitas']);
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      if (e.sinRed) {
        setState(() => _visitas ??= const []);
        return;
      }
      setState(() => _error = _textoDe(e));
    }
  }

  Future<void> _nueva() async {
    await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => RevisionNuevaPantalla(sesion: widget.sesion, cliente: widget.cliente, carro: _v)));
    if (mounted) _cargar();
  }

  @override
  Widget build(BuildContext context) {
    final p = aMapa(_v['proximo']);
    final visitas = _visitas;
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(title: Text(txt(_v, 'titulo'))),
      body: visitas == null
          ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                BloqueCheckin(
                  child: Row(
                    children: [
                      _fotoCarro(txt(_v, 'foto'), ancho: 96, alto: 72),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${txt(_v, 'titulo')} ${aInt(_v['anio'])}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta)),
                            Text(txt(widget.cliente, 'nombre'), style: TextStyle(fontSize: 13, color: pal.gris)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (p.isNotEmpty)
                  BloqueCheckin(
                    titulo: 'Próximo cambio',
                    lado: Text(txt(p, 'texto'), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: colorDeProximo(txt(p, 'estado')))),
                    child: Text([txt(p, 'fecha_txt'), txt(p, 'km_txt')].where((x) => x.isNotEmpty).join(' · a los '), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta)),
                  ),
                BloqueCheckin(
                  titulo: 'Visitas',
                  child: visitas.isEmpty
                      ? Text('Aún no tiene visitas. Empieza su primera revisión.', style: TextStyle(fontSize: 13.5, color: pal.gris))
                      : Column(children: [for (final x in visitas) FilaDeVisita(x: x, api: widget.sesion.api)]),
                ),
              ],
            ),
      bottomNavigationBar: _Pie(hijos: [_botonPrincipal(clave: const ValueKey('rv_nueva'), texto: 'Nueva revisión', alTocar: _nueva)]),
    );
  }
}

class FilaDeVisita extends StatelessWidget {
  const FilaDeVisita({super.key, required this.x, required this.api, this.titulo = ''});

  final Map<String, dynamic> x;
  final Api api;

  /// El carro, en las listas que mezclan varios. Vacío: la fecha.
  final String titulo;

  @override
  Widget build(BuildContext context) {
    final detalle = [aBool(x['cambio_aceite']) ? 'Cambio de aceite' : 'Revisión', txt(x, 'km_txt'), txt(x, 'tienda')].where((t) => t.isNotEmpty).join(' · ');
    return ListTile(
      key: ValueKey('rv_visita_${aInt(x['id'])}'),
      contentPadding: EdgeInsets.zero,
      title: Text(titulo.isEmpty ? txt(x, 'fecha') : titulo, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta)),
      subtitle: Text(titulo.isEmpty ? detalle : '${txt(x, 'fecha')} · $detalle', style: TextStyle(fontSize: 12.5, color: pal.gris)),
      trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: pastillasDePuntos(x)),
      onTap: () => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => RevisionVisitaPantalla(api: api, id: aInt(x['id'])))),
    );
  }
}

/// Una revisión paso a paso: kilometraje, aceite, las preguntas de la tienda, próximo cambio y guardar.
class RevisionNuevaPantalla extends StatefulWidget {
  const RevisionNuevaPantalla({super.key, required this.sesion, required this.cliente, required this.carro, this.revision, this.paso = 0});

  final SesionRevision sesion;
  final Map<String, dynamic> cliente;
  final Map<String, dynamic> carro;

  /// La que venía de un borrador.
  final RevisionNueva? revision;
  final int paso;

  @override
  State<RevisionNuevaPantalla> createState() => _RevisionNuevaPantallaState();
}

class _RevisionNuevaPantallaState extends State<RevisionNuevaPantalla> {
  late final RevisionNueva _r = widget.revision ?? (RevisionNueva(vehiculoId: aInt(widget.carro['id']))..locationId = widget.sesion.tienda);
  late int _i = widget.paso.clamp(0, _r.pasos.length - 1);
  late final Borrador? _borrador = widget.sesion.nuevoBorrador();
  late final _km = TextEditingController(text: _r.km);
  late final _marcaOtra = TextEditingController(text: _r.aceiteOtra ? _r.aceiteMarca : '');
  late final _tipoOtro = TextEditingController(text: _r.aceiteTipoOtro ? _r.aceiteTipo : '');
  late final _filtroNum = TextEditingController(text: _r.filtroNum);
  late final _proximoKm = TextEditingController(text: _r.proximoKm == 0 ? '' : '${_r.proximoKm}');
  late final _observaciones = TextEditingController(text: _r.observaciones);
  final _notas = <String, TextEditingController>{};
  final _lista = ScrollController();
  bool _guardando = false;

  CatalogoRevision get _cat => widget.sesion.catalogo;
  String get _paso => _r.pasos[_i];

  /// Las preguntas de la tienda de la revisión (6 nov 2026): cada tienda puede tener las suyas.
  List<Map<String, dynamic>> get _zonas => _cat.zonasDe(_r.locationId);
  Map<String, String> get _titulos => _cat.titulosDe(_r.locationId);

  @override
  void initState() {
    super.initState();
    // Un borrador de una versión que elegía la tienda al guardar puede venir sin ella: es la de la sesión.
    if (_r.locationId == 0) _r.locationId = widget.sesion.tienda;
  }

  @override
  void dispose() {
    _km.dispose();
    _marcaOtra.dispose();
    _tipoOtro.dispose();
    _filtroNum.dispose();
    _proximoKm.dispose();
    _observaciones.dispose();
    for (final c in _notas.values) {
      c.dispose();
    }
    _lista.dispose();
    super.dispose();
  }

  void _guardarBorrador() {
    _borrador?.guardarPronto(() => {'cliente': widget.cliente, 'carro': widget.carro, 'paso': _i, 'revision': _r.aBorrador()});
  }

  void _cambio(VoidCallback c) {
    setState(c);
    _guardarBorrador();
  }

  void _seguir() {
    final hoy = DateTime.now();
    final falta = _r.faltaEn(_paso, hoy: hoy, titulos: _titulos);
    if (falta != null) {
      avisoCorto(context, falta, mal: true);
      return;
    }
    if (_paso == 'revisar') {
      _guardar();
      return;
    }
    _cambio(() {
      _i++;
      if (_paso == 'proximo') {
        _r.proponerProximo(hoy);
        _proximoKm.text = _r.proximoKm == 0 ? '' : '${_r.proximoKm}';
      }
    });
    if (_lista.hasClients) _lista.jumpTo(0);
  }

  Future<void> _guardar() async {
    if (_guardando) return;
    setState(() => _guardando = true);
    try {
      var vehiculoIdReal = _r.vehiculoId;
      final camposCarroProv = ColaRevisionGratisOffline.instancia.camposCarroProvisional(vehiculoIdReal) ??
          (widget.carro['_carro_nuevo_campos'] is Map
              ? <String, String>{
                  for (final e in (widget.carro['_carro_nuevo_campos'] as Map).entries) '${e.key}': aTexto(e.value),
                }
              : null);
      if (vehiculoIdReal <= 0 && camposCarroProv != null) {
        final camposEnv = Map<String, String>.from(camposCarroProv);
        final fotoC = camposEnv['foto'] ?? '';
        if (RevisionGratisOffline.esFotoLocal(fotoC)) {
          camposEnv['foto'] = await RevisionGratisOffline.subirFotoDiferida(widget.sesion.api, fotoC);
          await RevisionGratisOffline.borrarFotoLocalSiPropia(fotoC);
        }
        final rVeh = exigirExito(await widget.sesion.api.post('/revision-gratis/vehiculo', camposEnv));
        final idSrv = aInt(aMapa(rVeh['vehiculo'])['id']);
        if (idSrv > 0) vehiculoIdReal = idSrv;
      }

      // Si alguna foto se tomó sin señal y ahora sí hay internet, se sube antes de mandar la revisión.
      for (final p in _r.puntos.values) {
        if (RevisionGratisOffline.esFotoLocal(p.ref)) {
          final anterior = p.ref;
          p.ref = await RevisionGratisOffline.subirFotoDiferida(widget.sesion.api, anterior);
          await RevisionGratisOffline.borrarFotoLocalSiPropia(anterior);
        }
      }

      final envio = _r.aEnvio()..['vehiculo_id'] = vehiculoIdReal;
      final r = exigirExito(await widget.sesion.api.postJson('/revision-gratis/visita', envio));
      await _borrador?.descartar();
      if (!mounted) return;
      Navigator.of(context).pushReplacement(MaterialPageRoute<void>(
        builder: (_) => RevisionListoPantalla(visita: aMapa(r['visita']), carro: widget.carro, cliente: widget.cliente),
      ));
    } on ApiError catch (e) {
      if (!mounted) return;
      if (e.sinRed) {
        final uid = widget.sesion.miId > 0
            ? widget.sesion.miId
            : (widget.sesion.api.cacheOffline?.usuarioActual ?? 1);
        await ColaRevisionGratisOffline.instancia.encolar(
          usuarioId: uid,
          tiendaId: _r.locationId,
          tiendaNombre: widget.sesion.nombreTienda(_r.locationId),
          cliente: widget.cliente,
          carro: widget.carro,
          envioVisita: _r.aEnvio(),
          local: widget.sesion.local,
        );
        await _borrador?.descartar();
        if (!mounted) return;
        final visitaSintetica = RevisionGratisOffline.sintetizarVisitaParaListo(
          revision: _r,
          zonasPlantilla: _zonas,
        );
        Navigator.of(context).pushReplacement(MaterialPageRoute<void>(
          builder: (_) => RevisionListoPantalla(
            visita: visitaSintetica,
            carro: widget.carro,
            cliente: widget.cliente,
          ),
        ));
        return;
      }
      setState(() => _guardando = false);
      avisoCorto(context, _textoDe(e), mal: true);
    }
  }

  Future<void> _fotoDe(String clave, ImageSource fuente) async {
    final p = _r.puntos[clave];
    if (p == null) return;
    final x = await pedirFoto(context, fuente, lado: _lado, calidad: _calidad);
    if (x == null || !mounted) return;
    setState(() => p.subiendo = true);
    try {
      final f = await widget.sesion.subirFoto(x.path);
      if (!mounted) return;
      _cambio(() {
        p
          ..ref = f.ref
          ..url = f.url
          ..subiendo = false;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => p.subiendo = false);
      avisoCorto(context, _textoDe(e), mal: true);
    }
  }

  Widget _pasoKm() {
    final previo = txt(aMapa(widget.carro['ultima']), 'km_txt');
    return BloqueCheckin(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: true, label: Text('Cambio y revisión', key: ValueKey('rv_con_cambio'))),
              ButtonSegment(value: false, label: Text('Solo revisión', key: ValueKey('rv_solo_revision'))),
            ],
            selected: {_r.cambio},
            onSelectionChanged: (s) => _cambio(() => _r.cambio = s.first),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('rv_km'),
            controller: _km,
            enabled: !_r.noMarca,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            maxLength: 7,
            onChanged: (t) => _cambio(() => _r.km = t),
            decoration: decoracionCheckin(_r.noMarca ? 'No marca' : 'Kilometraje'),
          ),
          if (previo.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('Última vez: $previo', style: TextStyle(fontSize: 12.5, color: pal.gris))),
          CheckboxListTile(
            key: const ValueKey('rv_no_marca'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text('No marca el kilometraje'),
            value: _r.noMarca,
            onChanged: (v) => _cambio(() => _r.noMarca = v ?? false),
          ),
        ],
      ),
    );
  }

  Widget _pasoAceite() {
    final previo = aMapa(widget.carro['cambio']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (previo.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: OutlinedButton(
              key: const ValueKey('rv_igual'),
              onPressed: () => _cambio(() {
                _r.igualQue(previo, _cat.aceites, tipos: _cat.tipos, filtros: _cat.clavesFiltro);
                _marcaOtra.text = _r.aceiteOtra ? _r.aceiteMarca : '';
                _tipoOtro.text = _r.aceiteTipoOtro ? _r.aceiteTipo : '';
                _filtroNum.text = _r.filtroNum;
              }),
              child: const Text('Igual que la última vez'),
            ),
          ),
        BloqueCheckin(
          titulo: 'Marca del aceite',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _chips([..._cat.aceites, 'Otra'], _r.aceiteOtra ? 'Otra' : _r.aceiteMarca, (m) {
                _cambio(() {
                  _r.aceiteOtra = m == 'Otra';
                  _r.aceiteMarca = _r.aceiteOtra ? _marcaOtra.text.trim() : m;
                });
              }),
              if (_r.aceiteOtra)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: TextField(
                    key: const ValueKey('rv_aceite_otra'),
                    controller: _marcaOtra,
                    textCapitalization: TextCapitalization.characters,
                    maxLength: 40,
                    onChanged: (t) => _cambio(() => _r.aceiteMarca = t),
                    decoration: decoracionCheckin('¿Cuál marca?'),
                  ),
                ),
            ],
          ),
        ),
        BloqueCheckin(titulo: 'Viscosidad', child: _chips(_cat.viscosidades, _r.aceiteViscosidad, (v) => _cambio(() => _r.aceiteViscosidad = v))),
        // «Otro» (7 nov 2026): el tipo escrito, hasta 20 letras.
        BloqueCheckin(
          titulo: 'Tipo',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _chips([..._cat.tipos, 'Otro'], _r.aceiteTipoOtro ? 'Otro' : _r.aceiteTipo, (v) {
                _cambio(() {
                  _r.aceiteTipoOtro = v == 'Otro';
                  _r.aceiteTipo = _r.aceiteTipoOtro ? _tipoOtro.text.trim() : v;
                });
              }),
              if (_r.aceiteTipoOtro)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: TextField(
                    key: const ValueKey('rv_tipo_otro'),
                    controller: _tipoOtro,
                    maxLength: 20,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: (t) => _cambio(() => _r.aceiteTipo = t),
                    decoration: decoracionCheckin('¿Cuál tipo?'),
                  ),
                ),
            ],
          ),
        ),
        BloqueCheckin(
          titulo: 'Cantidad de potes',
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton.outlined(key: const ValueKey('rv_menos'), tooltip: 'Menos', onPressed: () => _cambio(() => _r.potes = (_r.potes - 1).clamp(1, 30)), icon: const Icon(Icons.remove_rounded)),
              SizedBox(width: 120, child: Text(_r.cantidadTexto, textAlign: TextAlign.center, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.tinta))),
              IconButton.outlined(key: const ValueKey('rv_mas'), tooltip: 'Más', onPressed: () => _cambio(() => _r.potes = (_r.potes + 1).clamp(1, 30)), icon: const Icon(Icons.add_rounded)),
            ],
          ),
        ),
        BloqueCheckin(titulo: 'Filtro', child: _filtro()),
      ],
    );
  }

  /// El filtro por su referencia (7 nov 2026, Marcos): Millard, Wix o Web y el número; «Otra», la marca y la referencia. Tocar
  /// la elegida la quita: el filtro no es obligatorio. Se guarda como «WIX 51060».
  Widget _filtro() {
    final ref = _cat.filtros.where((f) => aTexto(f['clave']).toUpperCase() == _r.filtroRef).firstOrNull;
    Widget chip(String clave, String nombre) => ChoiceChip(
          key: ValueKey('rv_filtro_$clave'),
          label: Text(nombre),
          selected: _r.filtroRef == clave,
          onSelected: (_) => _cambio(() => _r.filtroRef = _r.filtroRef == clave ? '' : clave),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final f in _cat.filtros) chip(aTexto(f['clave']).toUpperCase(), txt(f, 'nombre')),
            chip('OTRA', 'Otra'),
          ],
        ),
        if (_r.filtroRef.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: TextField(
              key: const ValueKey('rv_filtro'),
              controller: _filtroNum,
              textCapitalization: TextCapitalization.characters,
              maxLength: 30,
              onChanged: (t) => _cambio(() => _r.filtroNum = t),
              decoration: decoracionCheckin(ref == null ? 'Marca y referencia: LP-101 LUBRIPLUS' : 'Referencia ${txt(ref, 'nombre')}: ${txt(ref, 'ejemplo')}'),
            ),
          ),
      ],
    );
  }

  Widget _punto(Map<String, dynamic> p) {
    final clave = txt(p, 'clave');
    final m = _r.puntos[clave];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(txt(p, 'titulo'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta)),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            children: [
              for (final e in const [estadoBien, estadoAtencion, estadoCambiar])
                ChoiceChip(
                  key: ValueKey('rv_${e}_$clave'),
                  label: Text(nombresDeEstado[e]!),
                  selected: m?.estado == e,
                  selectedColor: colorDeEstado(e).withValues(alpha: 0.18),
                  onSelected: (_) => _cambio(() => _r.marcar(clave, e)),
                ),
            ],
          ),
          if (m != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                if (m.url.isNotEmpty) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: RevisionGratisOffline.esFotoLocal(m.url)
                        ? Image.file(
                            RevisionGratisOffline.archivoFotoLocal(m.url),
                            width: 48,
                            height: 48,
                            fit: BoxFit.cover,
                          )
                        : FotoDeRed(urlDelSitio(m.url), ancho: 48, alto: 48),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: OutlinedButton.icon(
                    key: ValueKey('rv_foto_$clave'),
                    onPressed: m.subiendo ? null : () => _fotoDe(clave, ImageSource.camera),
                    icon: const Icon(Icons.photo_camera_rounded, size: 18),
                    label: Text(m.subiendo ? 'Subiendo…' : (m.url.isNotEmpty ? 'Otra foto' : (m.pideFoto ? 'Foto obligatoria' : 'Foto (opcional)'))),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _notas.putIfAbsent(clave, () => TextEditingController(text: m.nota)),
              maxLength: 200,
              onChanged: (t) => _cambio(() => m.nota = t),
              decoration: decoracionCheckin('Nota (opcional)'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _pasoPuntos() {
    final titulos = _titulos;
    final faltan = titulos.keys.where((k) => !_r.puntos.containsKey(k)).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final z in _zonas) BloqueCheckin(titulo: txt(z, 'titulo'), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final p in aListaDeMapas(z['puntos'])) _punto(p)])),
        if (faltan.isNotEmpty) OutlinedButton(key: const ValueKey('rv_todo_bien'), onPressed: () => _cambio(() => _r.todoBien(faltan)), child: Text('Los ${faltan.length} que faltan, bien')),
      ],
    );
  }

  Future<void> _elegirFecha() async {
    final hoy = DateTime.now();
    final d = await showDatePicker(
      context: context,
      firstDate: hoy.add(const Duration(days: 1)),
      lastDate: DateTime(hoy.year + 3),
      initialDate: DateTime.tryParse(_r.proximaFecha) ?? hoy.add(const Duration(days: 60)),
    );
    if (d != null && mounted) _cambio(() => _r.proximaFecha = fechaIso(d));
  }

  Widget _pasoProximo() {
    final hoy = DateTime.now();
    final km = _r.kmEntero ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_r.noMarca)
          BloqueCheckin(
            titulo: 'Próximo kilometraje',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  key: const ValueKey('rv_proximo_km'),
                  controller: _proximoKm,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  maxLength: 7,
                  onChanged: (t) => _cambio(() => _r.proximoKm = aInt(t)),
                  decoration: decoracionCheckin('Kilometraje'),
                ),
                _chips([for (final k in _cat.proximosKm) '+${milesKm(k)}'], _r.proximoKm > km ? '+${milesKm(_r.proximoKm - km)}' : '', (t) {
                  final suma = aInt(t.replaceAll(RegExp(r'\D'), ''));
                  _cambio(() {
                    _r.proximoKm = km + suma;
                    _proximoKm.text = '${_r.proximoKm}';
                  });
                }),
              ],
            ),
          ),
        BloqueCheckin(
          titulo: 'Próxima fecha',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _chips(
                [for (final m in _cat.proximosMeses) '$m ${m == 1 ? 'mes' : 'meses'}'],
                [for (final m in _cat.proximosMeses) if (sumarMeses(hoy, m) == _r.proximaFecha) '$m ${m == 1 ? 'mes' : 'meses'}'].firstOrNull ?? '',
                (t) => _cambio(() => _r.proximaFecha = sumarMeses(hoy, aInt(t.split(' ').first))),
              ),
              const SizedBox(height: 6),
              OutlinedButton.icon(key: const ValueKey('rv_fecha'), onPressed: _elegirFecha, icon: const Icon(Icons.event_rounded), label: Text(_r.proximaFecha.isEmpty ? 'Elegir fecha' : _r.proximaFecha)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _dato(String titulo, String valor) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 120, child: Text(titulo, style: TextStyle(fontSize: 13, color: pal.gris))),
            Expanded(child: Text(valor, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.tinta))),
          ],
        ),
      );

  Widget _pasoRevisar() {
    final total = _titulos.length;
    final sinRevisar = total - _r.puntos.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BloqueCheckin(
          titulo: 'Revisa antes de guardar',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _dato('Cliente', txt(widget.cliente, 'nombre')),
              if (_cat.ubicaciones.length > 1) _dato('Tienda', widget.sesion.nombreTienda(_r.locationId)),
              _dato('Kilometraje', _r.noMarca ? 'No marca' : '${milesKm(_r.kmEntero ?? 0)} km'),
              if (_r.cambio) ...[
                _dato('Aceite', [_r.aceiteMarca, '${_r.aceiteViscosidad} ${_r.aceiteTipo}', _r.cantidadTexto].join(' · ')),
                if (_r.filtroTexto.isNotEmpty) _dato('Filtro', _r.filtroTexto),
                _dato('Próximo cambio', _r.proximaFecha),
                if (!_r.noMarca) _dato('A los', '${milesKm(_r.proximoKm)} km'),
              ] else
                _dato('Visita', 'Solo revisión'),
              _dato('Bien', '${_r.cuenta(estadoBien)}'),
              if (_r.cuenta(estadoAtencion) > 0) _dato('Atención', '${_r.cuenta(estadoAtencion)}'),
              if (_r.cuenta(estadoCambiar) > 0) _dato('Cambiar', '${_r.cuenta(estadoCambiar)}'),
              if (sinRevisar > 0) _dato('Sin revisar', '$sinRevisar'),
            ],
          ),
        ),
        BloqueCheckin(
          titulo: 'Observaciones',
          child: TextField(
            key: const ValueKey('rv_observaciones'),
            controller: _observaciones,
            minLines: 2,
            maxLines: 5,
            maxLength: 2000,
            onChanged: (t) => _cambio(() => _r.observaciones = t),
            decoration: decoracionCheckin('Lo que quieras que lea el cliente'),
          ),
        ),
      ],
    );
  }

  static const _subtitulos = {'km': 'Kilometraje', 'aceite': 'Aceite y filtro', 'puntos': 'Las preguntas', 'proximo': 'Próximo cambio', 'revisar': 'Guardar'};

  @override
  Widget build(BuildContext context) {
    final ultimo = _paso == 'revisar';
    return PopScope(
      canPop: _i == 0 && !_guardando,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || _guardando) return;
        _cambio(() => _i--);
      },
      child: Scaffold(
        backgroundColor: pal.pantalla(pal.superficie),
        appBar: AppBar(
          title: Text('${txt(widget.carro, 'titulo')} · ${_subtitulos[_paso]}'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Center(child: BotonObservacionCheckin(api: widget.sesion.api)),
            ),
          ],
          bottom: PreferredSize(preferredSize: const Size.fromHeight(3), child: LinearProgressIndicator(minHeight: 3, value: (_i + 1) / _r.pasos.length)),
        ),
        body: ListView(
          controller: _lista,
          padding: const EdgeInsets.all(12),
          children: [
            switch (_paso) {
              'km' => _pasoKm(),
              'aceite' => _pasoAceite(),
              'puntos' => _pasoPuntos(),
              'proximo' => _pasoProximo(),
              _ => _pasoRevisar(),
            },
          ],
        ),
        bottomNavigationBar: _Pie(hijos: [_botonPrincipal(clave: const ValueKey('rv_seguir'), texto: _guardando ? 'Guardando…' : (ultimo ? 'Guardar revisión' : 'Seguir'), alTocar: _guardando ? null : _seguir)]),
      ),
    );
  }
}

class RevisionListoPantalla extends StatelessWidget {
  const RevisionListoPantalla({super.key, required this.visita, required this.carro, required this.cliente});

  final Map<String, dynamic> visita;
  final Map<String, dynamic> carro;
  final Map<String, dynamic> cliente;

  @override
  Widget build(BuildContext context) {
    final enColaOffline = aBool(visita['_pendiente_offline']);
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(title: const Text('Listo'), automaticallyImplyLeading: false),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 6),
            child: Icon(
              enColaOffline ? Icons.cloud_done_rounded : Icons.check_circle_rounded,
              size: 56,
              color: enColaOffline ? _ambar : _verde,
            ),
          ),
          Text(
            enColaOffline ? 'Revisión guardada sin conexión' : 'Revisión guardada',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.tinta),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text('${txt(carro, 'titulo')} · ${txt(cliente, 'nombre')}', textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: pal.gris)),
          ),
          if (enColaOffline)
            Container(
              key: const ValueKey('rv_listo_offline_banner'),
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: pal.claro(const Color(0xFFFEF3C7)),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _ambar.withValues(alpha: 0.45)),
              ),
              child: Text(
                'Quedó en la cola del teléfono con sus fotos y se enviará sola apenas regrese el internet.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.oscuro(_ambar)),
              ),
            ),
          ZonasDeRevision(zonas: aListaDeMapas(visita['zonas'])),
          if (txt(visita, 'proxima_fecha_txt').isNotEmpty)
            BloqueCheckin(
              titulo: 'Próximo cambio',
              child: Text([txt(visita, 'proxima_fecha_txt'), txt(visita, 'proximo_km_txt')].where((x) => x.isNotEmpty).join(' · a los '), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta)),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('Dile que escanee el QR de la tienda y ponga su cédula.', textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: pal.gris)),
          ),
        ],
      ),
      bottomNavigationBar: _Pie(hijos: [
        _botonPrincipal(
          clave: const ValueKey('rv_otra'),
          texto: 'Otra revisión',
          alTocar: () => Navigator.of(context).popUntil((r) => r.settings.name == _rutaInicio || r.isFirst),
        ),
      ]),
    );
  }
}

/// Una visita ya guardada, con sus puntos.
class RevisionVisitaPantalla extends StatefulWidget {
  const RevisionVisitaPantalla({super.key, required this.api, required this.id});

  final Api api;
  final int id;

  @override
  State<RevisionVisitaPantalla> createState() => _RevisionVisitaPantallaState();
}

class _RevisionVisitaPantallaState extends State<RevisionVisitaPantalla> {
  Map<String, dynamic>? _v;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() => _error = null);
    try {
      final r = exigirExito(await widget.api.get('/revision-gratis/visita/${widget.id}'));
      if (mounted) setState(() => _v = aMapa(r['visita']));
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = _textoDe(e));
    }
  }

  Widget _dato(String titulo, String valor) => valor.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 120, child: Text(titulo, style: TextStyle(fontSize: 13, color: pal.gris))),
              Expanded(child: Text(valor, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.tinta))),
            ],
          ),
        );

  @override
  Widget build(BuildContext context) {
    final v = _v;
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(title: Text(v == null ? 'Revisión' : txt(v, 'fecha'))),
      body: v == null
          ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                BloqueCheckin(
                  child: Row(
                    children: [
                      _fotoCarro(txt(v, 'foto'), ancho: 96, alto: 72),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${txt(v, 'carro')} ${aInt(v['anio']) == 0 ? '' : aInt(v['anio'])}'.trim(), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta)),
                            Text(txt(v, 'cliente'), style: TextStyle(fontSize: 13, color: pal.gris)),
                            if (txt(v, 'cedula').isNotEmpty) Text('Cédula ${txt(v, 'cedula')}', style: TextStyle(fontSize: 13, color: pal.gris)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                BloqueCheckin(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _dato('Tienda', txt(v, 'tienda')),
                      _dato('Atendió', txt(v, 'atendio')),
                      _dato('Kilometraje', txt(v, 'km_txt').isEmpty ? 'No marca' : txt(v, 'km_txt')),
                      _dato('Aceite', txt(v, 'aceite')),
                      _dato('Filtro', txt(v, 'filtro')),
                      _dato('Próximo cambio', txt(v, 'proxima_fecha_txt')),
                      _dato('A los', txt(v, 'proximo_km_txt')),
                      _dato('Contactado', txt(v, 'contactado')),
                      _dato('Nota', txt(v, 'contacto_nota')),
                      _dato('Observaciones', txt(v, 'observaciones')),
                    ],
                  ),
                ),
                ZonasDeRevision(zonas: aListaDeMapas(v['zonas'])),
              ],
            ),
    );
  }
}

const _rutaPlantilla = '/mi-panel/revision-gratis/plantilla';

class _Pregunta {
  _Pregunta(this.clave, String titulo) : ctrl = TextEditingController(text: titulo);

  /// Vacía: es nueva y el servidor le pone la suya al guardar.
  final String clave;
  final TextEditingController ctrl;
}

class _ZonaPlantilla {
  _ZonaPlantilla(this.clave, this.titulo, this.preguntas);

  final String clave;
  final String titulo;
  final List<_Pregunta> preguntas;
}

/// Las preguntas de cada tienda (6 nov 2026), como el editor de la web (`plantilla` de `chat/revision_gratis.blade.php`): cada
/// pregunta en su fila, sus flechas la mueven (pasado el borde de su zona entra en la de al lado), ✕ la quita y «Agregar
/// pregunta» suma una a la zona. Guardar manda la lista entera en su orden; lo que no va queda apagado. Las revisiones ya
/// hechas conservan lo que se preguntó.
class PlantillaRevisionPantalla extends StatefulWidget {
  const PlantillaRevisionPantalla({super.key, required this.api, required this.ubicaciones, required this.tienda, this.alGuardar});

  final Api api;
  final List<Map<String, dynamic>> ubicaciones;
  final int tienda;

  /// Las plantillas de todas las tiendas, como quedaron (`plantillas` de la respuesta): la herramienta las usa al momento.
  final void Function(List<Map<String, dynamic>>)? alGuardar;

  @override
  State<PlantillaRevisionPantalla> createState() => _PlantillaRevisionPantallaState();
}

class _PlantillaRevisionPantallaState extends State<PlantillaRevisionPantalla> {
  late int _tienda = widget.tienda != 0 ? widget.tienda : (widget.ubicaciones.length == 1 ? aInt(widget.ubicaciones.first['id']) : 0);
  List<_ZonaPlantilla>? _zonas;
  int _maxPuntos = 40;
  int _maxTitulo = 80;
  String? _error;
  bool _sucia = false;
  bool _guardando = false;
  int _pedido = 0;

  /// La recién agregada, para ponerle el cursor.
  _Pregunta? _nueva;

  /// Sube si se cancela el cambio de tienda: el desplegable vuelve a la que se está editando.
  int _vez = 0;

  @override
  void initState() {
    super.initState();
    if (_tienda != 0) _cargar();
  }

  @override
  void dispose() {
    _soltar(_zonas);
    super.dispose();
  }

  void _soltar(List<_ZonaPlantilla>? zonas) {
    for (final z in zonas ?? const <_ZonaPlantilla>[]) {
      for (final p in z.preguntas) {
        p.ctrl.dispose();
      }
    }
  }

  Future<void> _cargar() async {
    final mio = ++_pedido;
    final tienda = _tienda;
    setState(() => _error = null);
    try {
      final r = exigirExito(await widget.api.get(_rutaPlantilla, query: {'location_id': '$tienda'}));
      if (!mounted || mio != _pedido) return;
      final viejas = _zonas;
      setState(() {
        _zonas = [
          for (final z in aListaDeMapas(r['zonas']))
            _ZonaPlantilla(aTexto(z['clave']), aTexto(z['titulo']), [for (final p in aListaDeMapas(z['puntos'])) _Pregunta(aTexto(p['clave']), aTexto(p['titulo']))]),
        ];
        if (aInt(r['max_puntos']) > 0) _maxPuntos = aInt(r['max_puntos']);
        if (aInt(r['max_titulo']) > 0) _maxTitulo = aInt(r['max_titulo']);
        _sucia = false;
        _nueva = null;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => _soltar(viejas));
    } on ApiError catch (e) {
      if (mounted && mio == _pedido) setState(() => _error = _textoDe(e));
    }
  }

  Future<bool> _puedeDejarlo() async {
    if (!_sucia) return true;
    final si = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('¿Salir sin guardar?'),
        content: const Text('Tienes cambios en las preguntas que no se guardaron.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Seguir editando')),
          TextButton(key: const ValueKey('pz_descartar'), onPressed: () => Navigator.of(c).pop(true), child: const Text('Salir sin guardar')),
        ],
      ),
    );
    return si == true;
  }

  Future<void> _cambiarTienda(int t) async {
    if (t == _tienda) return;
    if (!await _puedeDejarlo()) {
      if (mounted) setState(() => _vez++);
      return;
    }
    if (!mounted) return;
    final viejas = _zonas;
    setState(() {
      _tienda = t;
      _zonas = null;
      _sucia = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _soltar(viejas));
    _cargar();
  }

  void _tocado() {
    if (!_sucia) setState(() => _sucia = true);
  }

  void _agregar(int z) {
    final p = _Pregunta('', '');
    setState(() {
      _zonas![z].preguntas.add(p);
      _nueva = p;
      _sucia = true;
    });
  }

  void _quitar(int z, int i) {
    final p = _zonas![z].preguntas[i];
    setState(() {
      _zonas![z].preguntas.removeAt(i);
      _sucia = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => p.ctrl.dispose());
  }

  /// Sube o baja una pregunta; pasado el borde de su zona, entra en la de al lado (`pzMover` de la web).
  void _mover(int z, int i, int d) {
    final zonas = _zonas!;
    final lista = zonas[z].preguntas;
    final j = i + d;
    setState(() {
      if (j >= 0 && j < lista.length) {
        final q = lista[i];
        lista[i] = lista[j];
        lista[j] = q;
      } else {
        final nz = z + d;
        if (nz < 0 || nz >= zonas.length) return;
        final m = lista.removeAt(i);
        if (d < 0) {
          zonas[nz].preguntas.add(m);
        } else {
          zonas[nz].preguntas.insert(0, m);
        }
      }
      _sucia = true;
    });
  }

  Future<void> _guardar() async {
    final zonas = _zonas;
    if (zonas == null || _guardando) return;
    if (zonas.any((z) => z.preguntas.any((p) => p.ctrl.text.trim().length < 2))) {
      avisoCorto(context, 'Hay una pregunta vacía. Escríbela o quítala.', mal: true);
      return;
    }
    final total = zonas.fold<int>(0, (a, z) => a + z.preguntas.length);
    if (total > _maxPuntos) {
      avisoCorto(context, 'Son demasiadas preguntas: hasta $_maxPuntos.', mal: true);
      return;
    }
    setState(() => _guardando = true);
    try {
      final r = exigirExito(await widget.api.postJson(_rutaPlantilla, {
        'location_id': _tienda,
        'zonas': [
          for (final z in zonas) {'clave': z.clave, 'puntos': [for (final p in z.preguntas) {'clave': p.clave, 'titulo': p.ctrl.text.trim()}]},
        ],
      }));
      widget.alGuardar?.call(aListaDeMapas(r['plantillas']));
      if (!mounted) return;
      setState(() {
        _guardando = false;
        _sucia = false;
      });
      avisoCorto(context, 'Preguntas guardadas. Valen desde la próxima revisión.');
      _cargar(); // las nuevas ya tienen su clave
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _guardando = false);
      avisoCorto(context, _textoDe(e), mal: true);
    }
  }

  Widget _fila(int zi, int i) {
    final zonas = _zonas!;
    final p = zonas[zi].preguntas[i];
    final primera = zi == 0 && i == 0;
    final ultima = zi == zonas.length - 1 && i == zonas[zi].preguntas.length - 1;
    return Padding(
      key: ObjectKey(p),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              key: ValueKey('pz_campo_${zi}_$i'),
              controller: p.ctrl,
              autofocus: identical(p, _nueva),
              maxLength: _maxTitulo,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => _tocado(),
              decoration: decoracionCheckin('Escribe la pregunta').copyWith(counterText: ''),
            ),
          ),
          IconButton(key: ValueKey('pz_subir_${zi}_$i'), tooltip: 'Subir', visualDensity: VisualDensity.compact, onPressed: primera ? null : () => _mover(zi, i, -1), icon: const Icon(Icons.arrow_upward_rounded)),
          IconButton(key: ValueKey('pz_bajar_${zi}_$i'), tooltip: 'Bajar', visualDensity: VisualDensity.compact, onPressed: ultima ? null : () => _mover(zi, i, 1), icon: const Icon(Icons.arrow_downward_rounded)),
          IconButton(key: ValueKey('pz_quitar_${zi}_$i'), tooltip: 'Quitar', visualDensity: VisualDensity.compact, onPressed: () => _quitar(zi, i), icon: Icon(Icons.close_rounded, color: pal.oscuro(_rojo))),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final zonas = _zonas;
    return PopScope(
      canPop: !_sucia,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _puedeDejarlo() && mounted) {
          setState(() => _sucia = false);
          Navigator.of(this.context).pop();
        }
      },
      child: Scaffold(
        backgroundColor: pal.pantalla(pal.superficie),
        appBar: AppBar(title: const Text('Preguntas de la revisión')),
        body: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            if (widget.ubicaciones.length > 1)
              Padding(
                key: ValueKey('pz_tienda_${_tienda}_$_vez'),
                padding: const EdgeInsets.only(bottom: 10),
                child: SelectorDeTienda(ubicaciones: widget.ubicaciones, valor: _tienda, alCambiar: _cambiarTienda),
              ),
            if (_tienda == 0)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 30),
                child: Text('Elige la tienda: cada una tiene sus preguntas.', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: pal.gris)),
              )
            else if (zonas == null)
              SizedBox(height: 260, child: CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar))
            else ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text('Valen para las revisiones nuevas. Las que ya se hicieron conservan lo que se preguntó.', style: TextStyle(fontSize: 13, color: pal.gris)),
              ),
              for (var zi = 0; zi < zonas.length; zi++)
                BloqueCheckin(
                  titulo: '${zonas[zi].titulo} · ${zonas[zi].preguntas.length}',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < zonas[zi].preguntas.length; i++) _fila(zi, i),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(key: ValueKey('pz_agregar_$zi'), onPressed: () => _agregar(zi), icon: const Icon(Icons.add_rounded), label: const Text('Agregar pregunta')),
                      ),
                    ],
                  ),
                ),
            ],
          ],
        ),
        bottomNavigationBar: zonas == null
            ? null
            : _Pie(hijos: [_botonPrincipal(clave: const ValueKey('pz_guardar'), texto: _guardando ? 'Guardando…' : 'Guardar preguntas', alTocar: _guardando ? null : _guardar)]),
      ),
    );
  }
}
