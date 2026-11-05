import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../api/almacen_local.dart';
import '../api/api.dart';
import '../api/borradores.dart';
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
// cédula, trae la ficha del cliente y hace el cambio de aceite y la revisión de 14 puntos. Son los MISMOS métodos de la web con
// el token (`RevisionGratisController`); el inicio, de `Api\RevisionGratisAppController`. El portal del cliente no va en la app.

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
  SesionRevision({required this.api, required this.catalogo, this.local, this.miId = 0});

  final Api api;
  final CatalogoRevision catalogo;
  final AlmacenLocal? local;
  final int miId;

  /// La tienda de la última revisión: un mecánico suele estar siempre en la misma.
  int ultimaTienda = 0;

  Borrador? nuevoBorrador() => local == null || miId <= 0 ? null : Borrador(local, clave: 'u${miId}_borrador_revision_gratis', vigencia: const Duration(days: 3));

  int get tiendaPropuesta {
    final u = catalogo.ubicaciones;
    if (u.length == 1) return aInt(u.first['id']);
    return u.any((x) => aInt(x['id']) == ultimaTienda) ? ultimaTienda : 0;
  }

  /// Cada foto se sube al tomarla: lo que se guarda después es su referencia.
  Future<({String ref, String url})> subirFoto(String ruta) async {
    final r = exigirExito(await api.subir('/revision-gratis/foto', campos: const {}, archivo: File(ruta), nombre: 'foto.jpg', campoArchivo: 'foto'));
    return (ref: aTexto(r['ref']), url: aTexto(r['url']));
  }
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
      child: url.isEmpty ? Container(width: ancho, height: alto, color: pal.superficie, child: Icon(Icons.directions_car_rounded, color: pal.gris)) : FotoDeRed(urlDelSitio(url), ancho: ancho, alto: alto),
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
              onTap: () => verImagenes(context, [NetworkImage(urlDelSitio(foto))], titulo: txt(p, 'titulo')),
              child: ClipRRect(borderRadius: BorderRadius.circular(8), child: FotoDeRed(urlDelSitio(foto), ancho: 52, alto: 52)),
            ),
        ],
      ),
    );
  }
}

/// El inicio: la cédula, la revisión sin terminar y lo de hoy.
class RevisionInicioPantalla extends StatefulWidget {
  const RevisionInicioPantalla({super.key, required this.api, this.local, this.miId = 0});

  final Api api;
  final AlmacenLocal? local;
  final int miId;

  @override
  State<RevisionInicioPantalla> createState() => _RevisionInicioPantallaState();
}

class _RevisionInicioPantallaState extends State<RevisionInicioPantalla> {
  final _cedula = TextEditingController();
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

  @override
  void dispose() {
    _cedula.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    setState(() => _error = null);
    try {
      final r = exigirExito(await widget.api.get('/revision-gratis/inicio'));
      final s = _s ?? SesionRevision(api: widget.api, catalogo: CatalogoRevision(r), local: widget.local, miId: widget.miId);
      final b = await s.nuevoBorrador()?.leer();
      if (!mounted) return;
      setState(() {
        _s = s;
        _hoy = aListaDeMapas(r['hoy']);
        _borrador = b;
      });
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = _textoDe(e));
    }
  }

  Future<void> _buscar([String? cedula]) async {
    final s = _s;
    final c = (cedula ?? _cedula.text).replaceAll(RegExp(r'\D'), '');
    if (s == null || _buscando) return;
    if (c.isEmpty) {
      avisoCorto(context, 'Escribe la cédula del cliente.', mal: true);
      return;
    }
    setState(() => _buscando = true);
    try {
      var datos = exigirExito(await s.api.get('/revision-gratis/ficha', query: {'cedula': c}));
      if (!mounted) return;
      setState(() => _buscando = false);
      // Sin nombre, la cédula no está en ningún lado: se registra, y nace de verdad con su primer carro.
      if (txt(aMapa(datos['cliente']), 'nombre').isEmpty) {
        final nuevo = await Navigator.of(context).push<Map<String, dynamic>>(MaterialPageRoute(builder: (_) => RevisionClientePantalla(sesion: s, cliente: aMapa(datos['cliente']))));
        if (nuevo == null || !mounted) return;
        datos = nuevo;
      }
      await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => RevisionFichaPantalla(sesion: s, datos: datos)));
      if (!mounted) return;
      _cedula.clear();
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

  @override
  Widget build(BuildContext context) {
    final b = _borrador;
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(title: const Text('🔧 Revisión gratis')),
      body: _s == null
          ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                BloqueCheckin(
                  titulo: 'Cédula del cliente',
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: const ValueKey('rv_cedula'),
                          controller: _cedula,
                          keyboardType: TextInputType.number,
                          textInputAction: TextInputAction.search,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                          maxLength: 10,
                          onSubmitted: (_) => _buscar(),
                          decoration: decoracionCheckin('Solo los números'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        key: const ValueKey('rv_buscar'),
                        onPressed: _buscando ? null : _buscar,
                        style: FilledButton.styleFrom(minimumSize: const Size(0, 48), backgroundColor: _verde),
                        child: Text(_buscando ? 'Buscando…' : 'Buscar'),
                      ),
                    ],
                  ),
                ),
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
              ],
            ),
    );
  }
}

/// Registrar a quien no aparece, o corregirlo. Devuelve `{cliente, vehiculos}`.
class RevisionClientePantalla extends StatefulWidget {
  const RevisionClientePantalla({super.key, required this.sesion, required this.cliente, this.editando = false});

  final SesionRevision sesion;
  final Map<String, dynamic> cliente;
  final bool editando;

  @override
  State<RevisionClientePantalla> createState() => _RevisionClientePantallaState();
}

class _RevisionClientePantallaState extends State<RevisionClientePantalla> {
  late final _nombre = TextEditingController(text: txt(widget.cliente, 'nombre'));
  late final _telefono = TextEditingController(text: txt(widget.cliente, 'telefono'));
  late int _contacto = aInt(widget.cliente['contact_id']);
  Timer? _espera;
  List<Map<String, dynamic>> _sugeridos = const [];
  bool _ocupado = false;

  @override
  void dispose() {
    _espera?.cancel();
    _nombre.dispose();
    _telefono.dispose();
    super.dispose();
  }

  /// Quien no aparece por la cédula puede estar por su teléfono: en las tiendas casi nadie tiene cédula en su ficha.
  void _alEscribirTelefono(String t) {
    _espera?.cancel();
    if (t.replaceAll(RegExp(r'\D'), '').length < 7) {
      if (_sugeridos.isNotEmpty) setState(() => _sugeridos = const []);
      return;
    }
    _espera = Timer(const Duration(milliseconds: 400), () async {
      try {
        final r = exigirExito(await widget.sesion.api.get('/revision-gratis/telefono', query: {'telefono': t}));
        if (mounted) setState(() => _sugeridos = aListaDeMapas(r['clientes']));
      } on ApiError {
        // Es solo una ayuda: sin ella se sigue escribiendo.
      }
    });
  }

  void _usar(Map<String, dynamic> c) {
    setState(() {
      _nombre.text = txt(c, 'nombre');
      _telefono.text = txt(c, 'telefono');
      _contacto = aInt(c['contact_id']);
      _sugeridos = const [];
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
      Navigator.of(context).pop(<String, dynamic>{'cliente': c, 'vehiculos': const <dynamic>[]});
      return;
    }
    setState(() => _ocupado = true);
    try {
      final r = exigirExito(await widget.sesion.api.post('/revision-gratis/cliente', {
        'cedula': txt(c, 'cedula'),
        'nombre': nombre,
        'telefono': _telefono.text.trim(),
        if (_contacto != 0) 'contact_id': '$_contacto',
      }));
      if (mounted) Navigator.of(context).pop(r);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _ocupado = false);
      avisoCorto(context, _textoDe(e), mal: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(title: Text(widget.editando ? 'Corregir el cliente' : 'Cliente nuevo')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          BloqueCheckin(
            titulo: widget.editando ? 'Cédula ${milesKm(aInt(widget.cliente['cedula']))}' : 'Esa cédula no aparece: ${milesKm(aInt(widget.cliente['cedula']))}',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(key: const ValueKey('rv_nombre'), controller: _nombre, textCapitalization: TextCapitalization.words, maxLength: 150, decoration: decoracionCheckin('Nombre y apellido')),
                const SizedBox(height: 8),
                TextField(key: const ValueKey('rv_telefono'), controller: _telefono, keyboardType: TextInputType.phone, maxLength: 30, onChanged: _alEscribirTelefono, decoration: decoracionCheckin('Teléfono')),
              ],
            ),
          ),
          if (_sugeridos.isNotEmpty)
            BloqueCheckin(
              titulo: 'Con ese teléfono',
              child: Column(
                children: [
                  for (final c in _sugeridos)
                    ListTile(
                      key: ValueKey('rv_sugerido_${aInt(c['contact_id'])}'),
                      contentPadding: EdgeInsets.zero,
                      title: Text(txt(c, 'nombre'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: pal.tinta)),
                      subtitle: Text(txt(c, 'telefono'), style: TextStyle(fontSize: 12.5, color: pal.gris)),
                      trailing: const Text('Es este'),
                      onTap: () => _usar(c),
                    ),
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

  void _poner(Map<String, dynamic> r) {
    setState(() {
      _cliente = aMapa(r['cliente']);
      _vehiculos = aListaDeMapas(r['vehiculos']);
    });
  }

  Future<void> _refrescar() async {
    try {
      final r = exigirExito(await widget.sesion.api.get('/revision-gratis/ficha', query: {'cedula': txt(_cliente, 'cedula')}));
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
                      Text('Cédula ${milesKm(aInt(_cliente['cedula']))}', style: TextStyle(fontSize: 13, color: pal.gris)),
                      if (telefono.isNotEmpty) Text(telefono, style: TextStyle(fontSize: 13, color: pal.gris)),
                    ],
                  ),
                ),
                if (aInt(_cliente['id']) != 0) TextButton(key: const ValueKey('rv_editar'), onPressed: _editar, child: const Text('Editar')),
              ],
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
  late int _tienda = widget.sesion.tiendaPropuesta;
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
    try {
      final r = exigirExito(await widget.sesion.api.post('/revision-gratis/vehiculo', {
        'cedula': txt(c, 'cedula'),
        'nombre': txt(c, 'nombre'),
        'telefono': txt(c, 'telefono'),
        if (aInt(c['contact_id']) != 0) 'contact_id': '${aInt(c['contact_id'])}',
        'marca': marca,
        'modelo': _modelo.text.trim(),
        'anio': _anio.text.trim(),
        'foto': _ref,
        'location_id': '$_tienda',
      }));
      if (!mounted) return;
      widget.sesion.ultimaTienda = _tienda;
      Navigator.of(context).pop(r);
    } on ApiError catch (e) {
      if (!mounted) return;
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
          if (cat.ubicaciones.length > 1) BloqueCheckin(titulo: 'Tienda', child: SelectorDeTienda(ubicaciones: cat.ubicaciones, valor: _tienda, alCambiar: (t) => setState(() => _tienda = t))),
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
    setState(() => _error = null);
    try {
      final r = exigirExito(await widget.sesion.api.get('/revision-gratis/carro/${aInt(widget.vehiculo['id'])}'));
      if (!mounted) return;
      setState(() {
        _v = aMapa(r['vehiculo']);
        _visitas = aListaDeMapas(r['visitas']);
      });
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = _textoDe(e));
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

/// Una revisión paso a paso: kilometraje, aceite, los 14 puntos, próximo cambio y guardar.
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
  late final RevisionNueva _r = widget.revision ?? (RevisionNueva(vehiculoId: aInt(widget.carro['id']))..locationId = widget.sesion.tiendaPropuesta);
  late int _i = widget.paso.clamp(0, _r.pasos.length - 1);
  late final Borrador? _borrador = widget.sesion.nuevoBorrador();
  late final _km = TextEditingController(text: _r.km);
  late final _marcaOtra = TextEditingController(text: _r.aceiteOtra ? _r.aceiteMarca : '');
  late final _filtro = TextEditingController(text: _r.filtro);
  late final _proximoKm = TextEditingController(text: _r.proximoKm == 0 ? '' : '${_r.proximoKm}');
  late final _observaciones = TextEditingController(text: _r.observaciones);
  final _notas = <String, TextEditingController>{};
  final _lista = ScrollController();
  bool _guardando = false;

  CatalogoRevision get _cat => widget.sesion.catalogo;
  String get _paso => _r.pasos[_i];

  @override
  void dispose() {
    _km.dispose();
    _marcaOtra.dispose();
    _filtro.dispose();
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
    final falta = _r.faltaEn(_paso, hoy: hoy, titulos: _cat.titulos);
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
      final r = exigirExito(await widget.sesion.api.postJson('/revision-gratis/visita', _r.aEnvio()));
      await _borrador?.descartar();
      if (!mounted) return;
      widget.sesion.ultimaTienda = _r.locationId;
      Navigator.of(context).pushReplacement(MaterialPageRoute<void>(
        builder: (_) => RevisionListoPantalla(visita: aMapa(r['visita']), carro: widget.carro, cliente: widget.cliente),
      ));
    } on ApiError catch (e) {
      if (!mounted) return;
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
                _r.igualQue(previo, _cat.aceites);
                _marcaOtra.text = _r.aceiteOtra ? _r.aceiteMarca : '';
                _filtro.text = _r.filtro;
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
        BloqueCheckin(titulo: 'Tipo', child: _chips(_cat.tipos, _r.aceiteTipo, (v) => _cambio(() => _r.aceiteTipo = v))),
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
        BloqueCheckin(
          titulo: 'Filtro',
          child: TextField(
            key: const ValueKey('rv_filtro'),
            controller: _filtro,
            textCapitalization: TextCapitalization.characters,
            maxLength: 40,
            onChanged: (t) => _cambio(() => _r.filtro = t),
            decoration: decoracionCheckin('LP-101, WL-7171…'),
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
                  ClipRRect(borderRadius: BorderRadius.circular(8), child: FotoDeRed(urlDelSitio(m.url), ancho: 48, alto: 48)),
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
    final titulos = _cat.titulos;
    final faltan = titulos.keys.where((k) => !_r.puntos.containsKey(k)).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final z in _cat.zonas) BloqueCheckin(titulo: txt(z, 'titulo'), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final p in aListaDeMapas(z['puntos'])) _punto(p)])),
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
    final total = _cat.titulos.length;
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
              _dato('Kilometraje', _r.noMarca ? 'No marca' : '${milesKm(_r.kmEntero ?? 0)} km'),
              if (_r.cambio) ...[
                _dato('Aceite', [_r.aceiteMarca, '${_r.aceiteViscosidad} ${_r.aceiteTipo}', _r.cantidadTexto].join(' · ')),
                if (_r.filtro.trim().isNotEmpty) _dato('Filtro', _r.filtro.trim().toUpperCase()),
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
        if (_cat.ubicaciones.length > 1) BloqueCheckin(titulo: 'Tienda', child: SelectorDeTienda(ubicaciones: _cat.ubicaciones, valor: _r.locationId, alCambiar: (t) => _cambio(() => _r.locationId = t))),
      ],
    );
  }

  static const _subtitulos = {'km': 'Kilometraje', 'aceite': 'Aceite y filtro', 'puntos': 'Los 14 puntos', 'proximo': 'Próximo cambio', 'revisar': 'Guardar'};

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
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(title: const Text('Listo'), automaticallyImplyLeading: false),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          const Padding(padding: EdgeInsets.only(top: 8, bottom: 6), child: Icon(Icons.check_circle_rounded, size: 56, color: _verde)),
          Text('Revisión guardada', textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.tinta)),
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text('${txt(carro, 'titulo')} · ${txt(cliente, 'nombre')}', textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: pal.gris)),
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
