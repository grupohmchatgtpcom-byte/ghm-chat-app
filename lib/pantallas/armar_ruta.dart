import 'package:flutter/material.dart';

import '../api/api.dart';
import '../modelos/fichas.dart';
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/apariencia.dart';
import '../ui/checkin_piezas.dart';
import '../ui/ficha_comun.dart';

const _verde = Color(0xFF15803D);

/// Armar la ruta de un pedido (`mi-panel/rutas/pedido/{id}`), como la hoja de `chat/proceso.blade.php`: dónde se entrega,
/// quién lo lleva y si la ruta se queda abierta para sumarle más pedidos o se cierra y le llega al chofer.
class ArmarRutaPantalla extends StatefulWidget {
  const ArmarRutaPantalla({super.key, required this.api, required this.pedidoId, required this.folio, this.recienVerificado = false});

  final Api api;
  final int pedidoId;
  final String folio;

  /// Se viene de verificarlo: quien verifica arma la ruta ahí mismo, y puede dejarla para después.
  final bool recienVerificado;

  @override
  State<ArmarRutaPantalla> createState() => _ArmarRutaPantallaState();
}

class _ArmarRutaPantallaState extends State<ArmarRutaPantalla> {
  final _direccion = TextEditingController();
  Map<String, dynamic>? _d;
  String? _error;
  int? _chofer;

  /// La ruta abierta a la que se suma; null, una nueva.
  int? _ruta;
  bool _cambiarDonde = false;
  bool _verOtros = false;
  bool _ocupado = false;

  List<Map<String, dynamic>> get _gente => aListaDeMapas(_d?['gente']);
  Map<String, dynamic> get _entrega => aMapa(_d?['entrega']);
  String get _guardada => txt(_entrega, 'guardada');
  bool get _pideDonde => _guardada.isEmpty || _cambiarDonde;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _direccion.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    setState(() => _error = null);
    try {
      final r = exigirExito(await widget.api.get('/mi-panel/rutas/pedido/${widget.pedidoId}'));
      if (!mounted) return;
      setState(() => _d = r);
      if (_gente.length == 1) _elegir(_gente.first);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje);
    }
  }

  List<Map<String, dynamic>> _abiertas(Map<String, dynamic> c) => aListaDeMapas(c['rutas']).where((r) => aBool(r['se_puede_sumar'])).toList();

  void _elegir(Map<String, dynamic> c) {
    final abiertas = _abiertas(c);
    setState(() {
      _chofer = aInt(c['id']);
      _ruta = abiertas.isEmpty ? null : aInt(abiertas.first['id']);
    });
  }

  Future<void> _mandar({required bool cerrar}) async {
    final donde = _pideDonde ? _direccion.text.trim() : _guardada;
    if (donde.isEmpty) {
      avisoCorto(context, 'Falta la ubicación de entrega: pega el enlace de Google Maps de donde recibe el cliente.', mal: true);
      return;
    }
    final chofer = _chofer;
    if (chofer == null) {
      avisoCorto(context, 'Elige quién lo lleva.', mal: true);
      return;
    }
    setState(() => _ocupado = true);
    try {
      final r = exigirExito(await widget.api.post('/mi-panel/rutas/pedido/${widget.pedidoId}', {
        'chofer_id': '$chofer',
        'shipping_address': donde,
        if (_ruta != null) 'ruta_id': '$_ruta',
        if (cerrar) 'cerrar': '1',
      }));
      if (!mounted) return;
      avisoCorto(context, txt(r, 'msg').isEmpty ? 'Listo.' : txt(r, 'msg'));
      Navigator.of(context).pop(true);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _ocupado = false);
      avisoCorto(context, e.sinRed ? '${e.avisoCorto}: no se guardó. Inténtalo de nuevo.' : e.mensaje, mal: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(title: Text('Armar ruta · ${widget.folio}')),
      body: d == null
          ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                if (widget.recienVerificado) _verificado(),
                _donde(),
                BloqueCheckin(titulo: aBool(d['pop']) ? 'Lo lleva quien lo pidió' : '¿Quién lo lleva?', child: _quien()),
              ],
            ),
      bottomNavigationBar: d == null ? null : _pie(),
    );
  }

  Widget _verificado() {
    final tinta = pal.oscuro(const Color(0xFF166534));
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
      decoration: BoxDecoration(color: pal.claro(const Color(0xFFF0FDF4)), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFBBF7D0))),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('✓ Pedido verificado', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: tinta)),
                Text('Elige quién lo lleva. Si no es ahora, queda en «Por asignar».', style: TextStyle(fontSize: 13, color: tinta)),
              ],
            ),
          ),
          TextButton(
            key: const ValueKey('ar_despues'),
            onPressed: () => Navigator.of(context).pop(),
            style: TextButton.styleFrom(foregroundColor: tinta, minimumSize: const Size(0, 44)),
            child: const Text('Después'),
          ),
        ],
      ),
    );
  }

  Widget _donde() {
    if (!_pideDonde) {
      final enlace = _guardada.toLowerCase().startsWith('http');
      final mapa = txt(_entrega, 'mapa');
      return BloqueCheckin(
        child: Row(
          children: [
            CircleAvatar(radius: 20, backgroundColor: pal.claro(const Color(0xFFDBEAFE)), child: const Text('📍', style: TextStyle(fontSize: 18))),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(enlace ? 'Ubicación de Google Maps' : _guardada, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
                  Text('Guardada del cliente', style: TextStyle(fontSize: 12.5, color: pal.gris)),
                ],
              ),
            ),
            if (mapa.isNotEmpty) TextButton(onPressed: () => abrirEnlace(context, mapa), child: const Text('Ver')),
            TextButton(key: const ValueKey('ar_cambiar'), onPressed: () => setState(() => _cambiarDonde = true), child: const Text('Cambiar')),
          ],
        ),
      );
    }
    final buscar = txt(_entrega, 'buscar');
    final visita = txt(_entrega, 'visita');
    return BloqueCheckin(
      titulo: '¿Dónde se entrega?',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('ar_direccion'),
            controller: _direccion,
            maxLength: 500,
            keyboardType: TextInputType.url,
            decoration: decoracionCheckin('Enlace de Google Maps o latitud,longitud'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => abrirEnlace(context, buscar.isEmpty ? 'https://www.google.com/maps' : buscar),
            icon: const Icon(Icons.search_rounded),
            label: const Text('Buscar en Google Maps'),
          ),
          if (visita.isNotEmpty)
            OutlinedButton.icon(
              key: const ValueKey('ar_visita'),
              onPressed: () => setState(() => _direccion.text = visita),
              icon: const Icon(Icons.place_outlined),
              label: const Text('Es donde se le visita'),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('En Google Maps: Compartir → Copiar enlace, y pégalo aquí. Queda guardado en el cliente.', style: TextStyle(fontSize: 12, color: pal.gris)),
          ),
        ],
      ),
    );
  }

  Widget _quien() {
    final gente = _gente;
    if (gente.isEmpty) return Text('No hay a quién asignarlo.', style: TextStyle(color: pal.gris));
    final choferes = gente.where((c) => aBool(c['chofer'])).toList();
    final otros = gente.where((c) => !aBool(c['chofer'])).toList();
    // Si la persona elegida es de los otros, la lista se queda abierta.
    final ver = _verOtros || otros.any((c) => aInt(c['id']) == _chofer);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final c in choferes.isEmpty ? otros : choferes) ..._persona(c),
        if (choferes.isNotEmpty && otros.isNotEmpty) ...[
          TextButton(
            key: const ValueKey('ar_otros'),
            onPressed: () => setState(() => _verOtros = !ver),
            style: TextButton.styleFrom(alignment: Alignment.centerLeft),
            child: Text('${ver ? '▾' : '▸'} Otros usuarios · ${otros.length}'),
          ),
          if (ver)
            for (final c in otros) ..._persona(c),
        ],
      ],
    );
  }

  List<Widget> _persona(Map<String, dynamic> c) {
    final id = aInt(c['id']);
    final on = _chofer == id;
    final v = aMapa(c['vehiculo']);
    final vehiculo = [txt(v, 'nombre'), txt(v, 'placa')].where((x) => x.isNotEmpty).join(' · ');
    final rutas = aListaDeMapas(c['rutas']);
    final abiertas = _abiertas(c);
    final acento = pal.azulPrimario;
    return [
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: on ? pal.claro(const Color(0xFFEFF6FF)) : pal.tarjeta,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: on ? acento : pal.borde, width: 1.5)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: ValueKey('ar_persona_$id'),
            onTap: _ocupado ? null : () => _elegir(c),
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  FotoPersona(foto: txt(c, 'foto'), nombre: txt(c, 'nombre')),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(txt(c, 'nombre'), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.tinta)),
                        Text(vehiculo.isEmpty ? 'Sin vehículo asignado' : vehiculo, style: TextStyle(fontSize: 12.5, color: pal.gris)),
                        if (rutas.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Wrap(
                              spacing: 4,
                              runSpacing: 4,
                              children: [
                                for (final r in rutas)
                                  Pastilla(
                                    'Ruta ${txt(r, 'nombre').toLowerCase()} · ${aInt(r['paradas'])}',
                                    fondo: aBool(r['se_puede_sumar']) ? const Color(0xFFDBEAFE) : const Color(0xFFF1F5F9),
                                    letra: aBool(r['se_puede_sumar']) ? const Color(0xFF1D4ED8) : pal.gris,
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  Icon(on ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded, color: on ? acento : pal.borde),
                ],
              ),
            ),
          ),
        ),
      ),
      if (on && abiertas.isNotEmpty)
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(12)),
          child: Column(
            children: [
              for (final r in abiertas)
                _Destino(
                  key: ValueKey('ar_destino_${aInt(r['id'])}'),
                  texto: 'Sumar a su ruta abierta · ${aInt(r['paradas'])} ${aInt(r['paradas']) == 1 ? 'pedido' : 'pedidos'}',
                  on: _ruta == aInt(r['id']),
                  alTocar: () => setState(() => _ruta = aInt(r['id'])),
                ),
              _Destino(key: const ValueKey('ar_destino_nueva'), texto: 'Ruta nueva', on: _ruta == null, alTocar: () => setState(() => _ruta = null)),
            ],
          ),
        ),
    ];
  }

  Widget _pie() {
    final forma = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
    return Material(
      color: pal.tarjeta,
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Row(
            children: [
              Expanded(
                flex: 2,
                child: OutlinedButton(
                  key: const ValueKey('ar_dejar'),
                  onPressed: _ocupado ? null : () => _mandar(cerrar: false),
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48), shape: forma),
                  child: const Text('Dejar abierta', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 3,
                child: FilledButton(
                  key: const ValueKey('ar_enviar'),
                  onPressed: _ocupado ? null : () => _mandar(cerrar: true),
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 48), backgroundColor: _verde, shape: forma),
                  child: Text(_ocupado ? 'Guardando…' : 'Cerrar y enviar', style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// La foto de quien lleva el pedido, o sus iniciales.
class FotoPersona extends StatelessWidget {
  const FotoPersona({required this.foto, required this.nombre});

  final String foto;
  final String nombre;

  String get _iniciales => nombre.trim().split(RegExp(r'\s+')).take(2).map((x) => x.isEmpty ? '' : x[0]).join().toUpperCase();

  @override
  Widget build(BuildContext context) {
    final iniciales = Container(
      width: 46,
      height: 46,
      alignment: Alignment.center,
      color: pal.claro(const Color(0xFFE0E7FF)),
      child: Text(_iniciales, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFF3730A3)))),
    );
    return ClipOval(child: foto.isEmpty ? iniciales : FotoDeRed(urlDelSitio(foto), ancho: 46, alto: 46, respaldo: iniciales));
  }
}

class _Destino extends StatelessWidget {
  const _Destino({super.key, required this.texto, required this.on, required this.alTocar});

  final String texto;
  final bool on;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: alTocar,
      borderRadius: BorderRadius.circular(10),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(
            children: [
              Icon(on ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded, size: 20, color: on ? pal.azulPrimario : pal.borde),
              const SizedBox(width: 10),
              Expanded(child: Text(texto, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.tinta))),
            ],
          ),
        ),
      ),
    );
  }
}
