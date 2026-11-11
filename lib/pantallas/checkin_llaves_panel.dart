import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api.dart';
import '../estado/checkin_llaves_estado.dart' show PuertaDelJuego, puertasDelJuego;
import '../estado/checkin_llaves_panel_estado.dart';
import '../modelos/fichas.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/checkin_llaves_comun.dart';
import '../ui/checkin_piezas.dart';
import '../ui/ficha_comun.dart';
import 'checkin_equipos_panel.dart' show tonoDeProceso;
import 'checkin_llaves.dart';
import 'juego_llaves.dart';
import 'visor_imagenes.dart';

// «Checkin llaves» de Mi panel (app 0.9.35, 11 nov 2026): las revisiones con su paso del proceso y los juegos de llaves; el
// checkin entero con «Confirmar (Dirección)» o «Verificar (presidencia)», y el juego con sus puertas y sus revisiones.

Color get _suelo => pal.pantalla(pal.superficie);
Color get _papel => pal.tarjeta;
Color get _tinta => pal.tinta;
Color get _suave => pal.oscuro(const Color(0xFF334155));
Color get _gris => pal.oscuro(const Color(0xFF475569));
Color get _linea => pal.claro(const Color(0xFFE2E8F0));
Color get _rojo => pal.oscuro(const Color(0xFFB91C1C));
Color get _bordeAlerta => pal.claro(const Color(0xFFFECACA));

const _azulBoton = Color(0xFF1D4ED8);
const _verdeBoton = Color(0xFF15803D);

const _cifras = [FontFeature.tabularFigures()];

/// Los pasos del proceso, por si el servidor no los nombra.
const _procesosDeSiempre = {'por_confirmar': 'Por confirmar', 'por_verificar': 'Por verificar', 'terminada': 'Terminada'};

/// Dos botones en el pie: el secundario a la izquierda.
Widget _pieDoble({required Widget izquierda, required Widget derecha}) => Material(
      color: _papel,
      elevation: 8,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: Row(children: [Expanded(child: izquierda), const SizedBox(width: 8), Expanded(child: derecha)]),
      ),
    );

Widget _botonClaro({required Key key, required String texto, required IconData icono, required VoidCallback alTocar}) => SizedBox(
      height: 50,
      child: OutlinedButton.icon(
        key: key,
        onPressed: alTocar,
        icon: Icon(icono, size: 19),
        label: Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
        style: OutlinedButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
      ),
    );

Widget _botonFuerte({required Key key, required String texto, required IconData icono, required VoidCallback alTocar}) => SizedBox(
      height: 50,
      child: FilledButton.icon(
        key: key,
        onPressed: alTocar,
        icon: Icon(icono, size: 19),
        label: Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
        style: FilledButton.styleFrom(backgroundColor: _azulBoton, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
      ),
    );

/// Un checkin en una lista: la foto de su primera puerta, dónde, cómo salió, quién y cuándo, y en qué paso va.
class FilaCheckinLlaves extends StatelessWidget {
  const FilaCheckinLlaves({super.key, required this.f, required this.alTocar});

  final Map<String, dynamic> f;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final cuando = aTexto(f['hace']).isNotEmpty ? aTexto(f['hace']) : '${aTexto(f['fecha'])} ${aTexto(f['hora'])}'.trim();
    final quien = [aTexto(f['usuario']), cuando].where((t) => t.isNotEmpty).join(' · ');
    final proceso = aTexto(f['proceso']);
    final falta = proceso == 'terminada' ? '' : aTexto(f['falta']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: _papel,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          key: ValueKey('cl_checkin_${aInt(f['id'])}'),
          borderRadius: BorderRadius.circular(16),
          onTap: alTocar,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: _linea)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    FotoJuegoLlaves(foto: aTexto(f['foto'])),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(aTexto(f['ubicacion']), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: _tinta)),
                          Text(cuentaDePuertas(f), style: TextStyle(fontSize: 13, color: _suave, fontFeatures: _cifras)),
                          if (quien.isNotEmpty) Text(quien, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: _gris)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    PastillaLlaves(aTexto(f['resultado_texto']), color: colorDeLlaves(f)),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Sello(aTexto(f['proceso_texto']), tonoDeProceso(proceso)),
                    const SizedBox(width: 8),
                    Expanded(child: Text(falta, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: _gris))),
                    Text(aTexto(f['codigo']), style: TextStyle(fontSize: 12.5, color: _gris, fontFeatures: _cifras)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class CheckinLlavesPanelPantalla extends StatefulWidget {
  const CheckinLlavesPanelPantalla({super.key, required this.api, this.estado});

  final Api api;

  /// Para las pruebas.
  final CheckinLlavesPanelEstado? estado;

  @override
  State<CheckinLlavesPanelPantalla> createState() => _CheckinLlavesPanelPantallaState();
}

class _CheckinLlavesPanelPantallaState extends State<CheckinLlavesPanelPantalla> {
  late final CheckinLlavesPanelEstado _e = widget.estado ?? CheckinLlavesPanelEstado(widget.api);
  final _buscar = TextEditingController();

  @override
  void initState() {
    super.initState();
    _e.addListener(_alCambiar);
    _e.abrir();
  }

  @override
  void dispose() {
    _e.removeListener(_alCambiar);
    _e.cerrar();
    _buscar.dispose();
    super.dispose();
  }

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  Future<void> _nuevo() async {
    final hecho = await abrirCheckinLlaves(context, api: widget.api);
    if (hecho == null || !mounted) return;
    avisoCorto(context, hecho);
    await _e.recargar();
  }

  /// «Registrar juego»: con «Hacer el checkin ahora», se abre la herramienta en ese juego.
  Future<void> _registrar() async {
    final r = await abrirJuegoLlaves(context, api: widget.api);
    if (r == null || !mounted) return;
    var aviso = r.aviso;
    if (r.hacerCheckin && r.id > 0) {
      final hecho = await abrirCheckinLlaves(context, api: widget.api, juego: r.id);
      if (!mounted) return;
      aviso = hecho ?? aviso;
    }
    avisoCorto(context, aviso);
    await _e.recargar();
  }

  Future<void> _abrirCheckin(int id) async {
    var cambio = false;
    await Navigator.of(context).push<void>(MaterialPageRoute<void>(
      builder: (_) => CheckinLlavesPantalla(api: widget.api, id: id, alCambiar: () => cambio = true),
    ));
    if (cambio) await _e.recargar();
  }

  Future<void> _abrirJuego(int id) async {
    await Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => JuegoLlavesPantalla(api: widget.api, id: id)));
    await _e.recargar();
  }

  Widget? _pie() {
    if (_e.cargando || _e.error != null) return null;
    final nuevo = _e.puedeHacer;
    final registrar = _e.puedeGestionar;
    if (nuevo && registrar) {
      return _pieDoble(
        izquierda: _botonClaro(key: const ValueKey('cl_registrar'), texto: 'Registrar juego', icono: Icons.add_rounded, alTocar: _registrar),
        derecha: _botonFuerte(key: const ValueKey('cl_nuevo'), texto: 'Nuevo checkin', icono: Icons.door_front_door_outlined, alTocar: _nuevo),
      );
    }
    if (nuevo) return botonDePieCheckin(key: const ValueKey('cl_nuevo'), texto: 'Nuevo checkin', icono: Icons.door_front_door_outlined, color: _azulBoton, alTocar: _nuevo);
    if (registrar) return botonDePieCheckin(key: const ValueKey('cl_registrar'), texto: 'Registrar juego', icono: Icons.add_rounded, color: _azulBoton, alTocar: _registrar);
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final pie = _pie();
    return Scaffold(
      backgroundColor: _suelo,
      body: SafeArea(
        child: Column(
          children: [
            cabeceraCheckin(context, titulo: 'Checkin llaves'),
            Expanded(
              child: _e.cargando
                  ? const CargandoFicha()
                  : _e.error != null
                      ? CargandoFicha(error: _e.error, alReintentar: _e.abrir)
                      : RefreshIndicator(onRefresh: _e.recargar, child: _lista()),
            ),
            if (pie != null) pie,
          ],
        ),
      ),
    );
  }

  Widget _lista() {
    final hijos = <Widget>[
      if (_e.veLista) _pestanas(),
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          key: const ValueKey('cl_buscar'),
          controller: _buscar,
          autocorrect: false,
          onChanged: _e.buscar,
          style: const TextStyle(fontSize: 16),
          decoration: decoracionCheckin(_e.enJuegos ? 'Ubicación, dirección o código' : 'Ubicación, código o quién lo hizo', icono: Icons.search_rounded),
        ),
      ),
      if (!_e.enJuegos) _chipsProceso(),
      const SizedBox(height: 6),
      ..._filas(),
    ];
    return ListView(physics: const AlwaysScrollableScrollPhysics(), padding: const EdgeInsets.fromLTRB(14, 12, 14, 24), children: hijos);
  }

  Widget _pestanas() => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: pal.claro(const Color(0xFFE2E8F0)), borderRadius: BorderRadius.circular(12)),
        child: Row(
          children: [
            Expanded(child: _pestana('Revisiones', 'revisiones', !_e.enJuegos, false)),
            Expanded(child: _pestana('Juegos', 'juegos', _e.enJuegos, true)),
          ],
        ),
      );

  Widget _pestana(String t, String clave, bool on, bool juegos) => Semantics(
        button: true,
        selected: on,
        child: GestureDetector(
          key: ValueKey('cl_tab_$clave'),
          onTap: () {
            _buscar.clear();
            _e.cambiarLista(juegos);
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOut,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: on ? _papel : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              boxShadow: on ? const [BoxShadow(color: Color(0x14000000), blurRadius: 3, offset: Offset(0, 1))] : null,
            ),
            child: Text(t, style: TextStyle(fontSize: 14.5, fontWeight: on ? FontWeight.w800 : FontWeight.w600, color: on ? _tinta : _gris)),
          ),
        ),
      );

  /// Primero lo que espera a alguien. «Todas» cuenta las de los tres pasos.
  Widget _chipsProceso() {
    final c = _e.cuentas;
    final textos = {..._procesosDeSiempre, for (final p in _e.procesos) p.clave: p.texto};
    final todas = c == null ? null : _procesosDeSiempre.keys.fold<int>(0, (s, k) => s + (c[k] ?? 0));
    return tiraCheckin([
      chipCheckin(key: const ValueKey('cl_proceso_todas'), texto: 'Todas', numero: todas, on: _e.proceso.isEmpty, alTocar: () => _e.filtrarProceso('')),
      for (final k in _procesosDeSiempre.keys)
        chipCheckin(
          key: ValueKey('cl_proceso_$k'),
          texto: textos[k]!,
          numero: c == null ? null : (c[k] ?? 0),
          resaltar: k.startsWith('por_'),
          on: _e.proceso == k,
          alTocar: () => _e.filtrarProceso(k),
        ),
    ]);
  }

  List<Widget> _esqueleto() => [
        for (var k = 0; k < 3; k++) Container(height: 104, margin: const EdgeInsets.only(bottom: 10), decoration: BoxDecoration(color: _linea, borderRadius: BorderRadius.circular(16))),
      ];

  List<Widget> _filas() {
    if (_e.falloLista) return [vacioCheckin('No se pudo cargar', 'Revisa la conexión.', reintentar: _e.recargar)];
    if (_e.enJuegos) {
      final js = _e.juegos;
      if (_e.cargandoLista && js == null) return _esqueleto();
      if (js == null || js.isEmpty) {
        return [
          _e.q.isEmpty
              ? vacioCheckin('Todavía no hay juegos de llaves', _e.puedeGestionar ? 'Registra el primero con «Registrar juego».' : 'Cuando registren uno, sale aquí.')
              : vacioCheckin('Ningún juego coincide', 'Prueba con otra ubicación o dirección.'),
        ];
      }
      return [for (final j in js) FilaJuegoLlaves(key: ValueKey('cl_juego_${aInt(j['id'])}'), j: j, alTocar: () => _abrirJuego(aInt(j['id'])))];
    }
    if (_e.cargandoLista && _e.filas.isEmpty) return _esqueleto();
    if (_e.filas.isEmpty) {
      final filtrada = _e.q.isNotEmpty || _e.proceso.isNotEmpty;
      return [vacioCheckin(filtrada ? 'Ningún checkin con esos filtros' : 'Todavía no hay checkins de llaves', filtrada ? 'Prueba quitando alguno.' : 'Los que se hagan salen aquí.')];
    }
    return [
      for (final f in _e.filas) FilaCheckinLlaves(f: f, alTocar: () => _abrirCheckin(aInt(f['id']))),
      if (_e.mas)
        Center(
          child: TextButton(key: const ValueKey('cl_mas'), onPressed: _e.cargandoLista ? null : _e.verMas, child: Text(_e.cargandoLista ? 'Cargando…' : 'Cargar más')),
        ),
    ];
  }
}

/// El checkin entero: cómo salió, cada puerta con su foto, sus pasos y lo que puede hacer quien mira. También se abre desde
/// la ficha del chat.
class CheckinLlavesPantalla extends StatefulWidget {
  const CheckinLlavesPantalla({super.key, required this.api, required this.id, this.alCambiar});

  final Api api;
  final int id;

  /// Se confirmó o se verificó: la lista de detrás ya no dice lo mismo.
  final VoidCallback? alCambiar;

  @override
  State<CheckinLlavesPantalla> createState() => _CheckinLlavesPantallaState();
}

class _CheckinLlavesPantallaState extends State<CheckinLlavesPantalla> {
  Map<String, dynamic>? _d;
  String? _error;
  bool _enviando = false;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() => _error = null);
    try {
      final r = await widget.api.get('/mi-panel/checkin-llaves/${widget.id}');
      if (mounted) setState(() => _d = r['checkin'] is Map ? aMapa(r['checkin']) : r);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.sinRed ? '${e.avisoCorto}. Toca para reintentar.' : e.mensaje);
    }
  }

  Future<void> _paso(String accion) async {
    if (_enviando) return;
    final confirmar = accion == 'confirmar';
    final si = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(confirmar ? '¿Confirmar este checkin?' : '¿Verificar este checkin?'),
        content: Text(confirmar ? 'Queda confirmado por Dirección y pasa a la verificación de presidencia.' : 'Queda verificado por presidencia y el checkin termina.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Cancelar')),
          FilledButton(key: const ValueKey('cl_paso_si'), onPressed: () => Navigator.of(c).pop(true), child: Text(confirmar ? 'Confirmar' : 'Verificar')),
        ],
      ),
    );
    if (si != true || !mounted) return;
    setState(() => _enviando = true);
    try {
      final r = exigirExito(await widget.api.post('/mi-panel/checkin-llaves/${widget.id}/$accion'));
      if (!mounted) return;
      HapticFeedback.lightImpact();
      if (r['checkin'] is Map) {
        setState(() => _d = aMapa(r['checkin']));
      } else {
        await _cargar();
      }
      widget.alCambiar?.call();
      if (mounted) avisoCorto(context, aTexto(r['msg']).isNotEmpty ? aTexto(r['msg']) : (confirmar ? 'Confirmado. Sigue la verificación de presidencia.' : 'Verificado: el checkin quedó terminado.'));
    } on ApiError catch (e) {
      if (!mounted) return;
      avisoCorto(context, e.sinRed ? 'Sin conexión: no se guardó. Vuelve a intentarlo.' : e.mensaje, mal: true);
      // Si ya no le tocaba (otro lo hizo antes), se pone al día.
      if (!e.sinRed) await _cargar();
    }
    if (mounted) setState(() => _enviando = false);
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    return Scaffold(
      backgroundColor: _suelo,
      body: SafeArea(
        child: Column(
          children: [
            cabeceraCheckin(context, titulo: d == null ? 'Checkin de llaves' : aTexto(d['codigo']), subtitulo: d == null ? '' : aTexto(d['ubicacion'])),
            Expanded(child: d != null ? _detalle(d) : CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)),
            if (d != null && aBool(d['puede_confirmar']))
              botonDePieCheckin(key: const ValueKey('cl_confirmar'), texto: 'Confirmar (Dirección)', icono: Icons.check_rounded, color: _verdeBoton, ocupado: _enviando, alTocar: _enviando ? null : () => _paso('confirmar')),
            if (d != null && aBool(d['puede_verificar']))
              botonDePieCheckin(key: const ValueKey('cl_verificar'), texto: 'Verificar (presidencia)', icono: Icons.verified_outlined, color: _verdeBoton, ocupado: _enviando, alTocar: _enviando ? null : () => _paso('verificar')),
          ],
        ),
      ),
    );
  }

  void _verFotos(List<Map<String, dynamic>> conFoto, Map<String, dynamic> p) => verImagenes(
        context,
        [for (final x in conFoto) NetworkImage(urlDelSitio(aTexto(x['foto'])))],
        inicial: conFoto.indexOf(p),
        titulo: 'Fotos del checkin',
        titulos: [for (final x in conFoto) '${aTexto(x['nombre'])} · ${aTexto(x['estado_texto'])}'],
      );

  Widget _detalle(Map<String, dynamic> d) {
    final puertas = aListaDeMapas(d['puertas_detalle']);
    final conFoto = [for (final p in puertas) if (aTexto(p['foto']).isNotEmpty) p];
    final fallas = [for (final p in puertas) if (aTexto(p['estado']).isNotEmpty && aTexto(p['estado']) != 'bueno') p];
    final observacion = aTexto(d['observacion']).trim();
    final juegoFoto = aTexto(d['juego_foto']);
    final n = aInt(d['puertas']) > 0 ? aInt(d['puertas']) : puertas.length;
    final juegoId = aInt(d['juego_id']);
    final datos = [
      ('Juego', aTexto(d['juego_codigo'])),
      ('Llaves', aInt(d['llaves']) > 0 ? '${aInt(d['llaves'])}' : ''),
      ('Ubicación', aTexto(d['ubicacion'])),
      ('Dirección', aTexto(d['direccion'])),
      ('Revisó', aTexto(d['usuario'])),
      ('Fecha', '${aTexto(d['fecha'])} ${aTexto(d['hora'])}'.trim()),
    ].where((x) => x.$2.isNotEmpty).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
      children: [
        BloqueCheckin(
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(aTexto(d['resultado_texto']), key: const ValueKey('cl_resultado'), style: TextStyle(fontSize: 40, height: 1, fontWeight: FontWeight.w900, letterSpacing: -1.1, color: pal.oscuro(colorDeLlaves(d)))),
                    const SizedBox(height: 8),
                    Text('$n ${n == 1 ? 'puerta' : 'puertas'} · ${cuentaDePuertas(d)}', style: TextStyle(fontSize: 13.5, color: _gris, fontFeatures: _cifras)),
                  ],
                ),
              ),
              if (juegoFoto.isNotEmpty)
                Semantics(
                  button: true,
                  label: 'Ver la foto del juego',
                  child: GestureDetector(
                    onTap: () => verImagenes(context, [NetworkImage(urlDelSitio(juegoFoto))], titulo: aTexto(d['ubicacion'])),
                    child: FotoJuegoLlaves(foto: juegoFoto, lado: 64),
                  ),
                ),
            ],
          ),
        ),
        BloqueCheckin(
          titulo: 'Proceso',
          lado: Sello(aTexto(d['proceso_texto']), tonoDeProceso(aTexto(d['proceso']))),
          child: _PasosLlaves(pasos: aListaDeMapas(d['pasos'])),
        ),
        if (fallas.isNotEmpty)
          BloqueCheckin(
            titulo: fallas.length == 1 ? 'Lo que falla' : 'Lo que falla (${fallas.length})',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final p in fallas)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      '⚠️ ${aTexto(p['nombre'])} · ${aTexto(p['estado_texto'])}${aTexto(p['observacion']).trim().isEmpty ? '' : ' — ${aTexto(p['observacion']).trim()}'}',
                      style: TextStyle(fontSize: 14, height: 1.35, fontWeight: FontWeight.w600, color: pal.oscuro(colorDeLlaves(p))),
                    ),
                  ),
              ],
            ),
          ),
        if (observacion.isNotEmpty) BloqueCheckin(titulo: 'Observación', child: Text(observacion, style: TextStyle(fontSize: 14, height: 1.4, color: _tinta))),
        if (puertas.isNotEmpty)
          BloqueCheckin(
            titulo: 'Cada puerta',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (k, p) in puertas.indexed)
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(border: k == 0 ? null : Border(top: BorderSide(color: _linea))),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (aTexto(p['foto']).isNotEmpty)
                          Semantics(
                            button: true,
                            label: 'Ver la foto de ${aTexto(p['nombre'])}',
                            child: GestureDetector(
                              key: ValueKey('cl_foto_${aInt(p['puerta_id'])}'),
                              onTap: () => _verFotos(conFoto, p),
                              child: ClipRRect(borderRadius: BorderRadius.circular(12), child: FotoDeRed(urlDelSitio(aTexto(p['foto'])), alto: 88, ancho: 88)),
                            ),
                          )
                        else
                          FotoJuegoLlaves(foto: '', lado: 88, radio: 12),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(aTexto(p['nombre']), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _tinta)),
                              const SizedBox(height: 5),
                              PastillaLlaves(aTexto(p['estado_texto']), color: colorDeLlaves(p)),
                              if (aTexto(p['observacion']).trim().isNotEmpty)
                                Padding(padding: const EdgeInsets.only(top: 5), child: Text(aTexto(p['observacion']).trim(), style: TextStyle(fontSize: 13, height: 1.35, color: _gris))),
                            ],
                          ),
                        ),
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
              if (datos.isNotEmpty) DatosCheckin(datos),
              if (d['juego_activo'] == false)
                const Padding(padding: EdgeInsets.only(top: 10), child: Align(alignment: Alignment.centerLeft, child: Sello('Juego desincorporado', tonoGris))),
              if (juegoId > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      key: const ValueKey('cl_ver_juego'),
                      onPressed: () => Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => JuegoLlavesPantalla(api: widget.api, id: juegoId))),
                      icon: const Icon(Icons.key_rounded, size: 18),
                      label: const Text('Ver el juego'),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Los pasos del proceso (hecho, Dirección, presidencia): lo hecho con quién y cuándo, lo que sigue resaltado.
class _PasosLlaves extends StatelessWidget {
  const _PasosLlaves({required this.pasos});

  final List<Map<String, dynamic>> pasos;

  @override
  Widget build(BuildContext context) {
    final aqui = pasos.indexWhere((p) => !aBool(p['hecho']));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (k, p) in pasos.indexed)
          Padding(
            padding: EdgeInsets.only(bottom: k == pasos.length - 1 ? 0 : 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 24,
                  height: 24,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: aBool(p['hecho']) ? _verdeBoton : (k == aqui ? _azulBoton : null),
                    border: aBool(p['hecho']) || k == aqui ? null : Border.all(color: pal.claro(const Color(0xFFCBD5E1)), width: 2),
                  ),
                  child: aBool(p['hecho'])
                      ? const Icon(Icons.check_rounded, size: 15, color: Colors.white)
                      : Text('${k + 1}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: k == aqui ? Colors.white : _gris)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(aTexto(p['texto']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _tinta)),
                      Text(
                        aBool(p['hecho']) ? [aTexto(p['quien']), aTexto(p['cuando'])].where((t) => t.isNotEmpty).join(' · ') : (k == aqui ? 'Le toca ahora' : 'Pendiente'),
                        style: TextStyle(fontSize: 13, color: _gris),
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

/// El juego: dónde está, sus puertas con sus dos fotos, su nota y sus revisiones. También se abre desde la ficha del chat.
class JuegoLlavesPantalla extends StatefulWidget {
  const JuegoLlavesPantalla({super.key, required this.api, required this.id});

  final Api api;
  final int id;

  @override
  State<JuegoLlavesPantalla> createState() => _JuegoLlavesPantallaState();
}

class _JuegoLlavesPantallaState extends State<JuegoLlavesPantalla> {
  Map<String, dynamic>? _j;
  String? _error;
  bool _desincorporando = false;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() => _error = null);
    try {
      final r = await widget.api.get('/mi-panel/checkin-llaves/juegos/${widget.id}');
      if (mounted) setState(() => _j = r['juego'] is Map ? aMapa(r['juego']) : r);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.sinRed ? '${e.avisoCorto}. Toca para reintentar.' : e.mensaje);
    }
  }

  Future<void> _hacerCheckin() async {
    final hecho = await abrirCheckinLlaves(context, api: widget.api, juego: widget.id);
    if (hecho == null || !mounted) return;
    avisoCorto(context, hecho);
    await _cargar();
  }

  Future<void> _editar() async {
    final j = _j;
    if (j == null) return;
    final r = await abrirJuegoLlaves(context, api: widget.api, juego: j);
    if (r == null || !mounted) return;
    avisoCorto(context, r.aviso);
    await _cargar();
  }

  /// Sale de los juegos activos: ya no se revisa. Pide confirmación.
  Future<void> _desincorporar() async {
    final ubicacion = aTexto(_j?['ubicacion']);
    final si = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('¿Desincorporar este juego?'),
        content: Text('${ubicacion.isEmpty ? 'El juego' : 'El juego de $ubicacion'} ya no sale para revisar. Sus revisiones de antes se quedan.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Cancelar')),
          TextButton(
            key: const ValueKey('cl_desincorporar_si'),
            onPressed: () => Navigator.of(c).pop(true),
            child: Text('Desincorporar', style: TextStyle(color: _rojo, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
    if (si != true || !mounted) return;
    setState(() => _desincorporando = true);
    try {
      final r = exigirExito(await widget.api.post('/mi-panel/checkin-llaves/juegos/${widget.id}/desincorporar'));
      if (!mounted) return;
      HapticFeedback.lightImpact();
      avisoCorto(context, aTexto(r['msg']).isEmpty ? 'Juego desincorporado.' : aTexto(r['msg']));
      if (r['juego'] is Map) {
        setState(() => _j = aMapa(r['juego']));
      } else {
        await _cargar();
      }
    } on ApiError catch (e) {
      if (mounted) avisoCorto(context, e.sinRed ? 'Sin conexión: no se guardó. Vuelve a intentarlo.' : e.mensaje, mal: true);
    }
    if (mounted) setState(() => _desincorporando = false);
  }

  @override
  Widget build(BuildContext context) {
    final j = _j;
    final activo = aTexto(j?['estado']) == 'activo';
    final revisar = j != null && activo && aBool(j['puede_revisar']);
    final editar = j != null && aBool(j['editable']);
    final subtitulo = j == null ? '' : [aTexto(j['codigo']), aTexto(j['estado_texto'])].where((t) => t.isNotEmpty).join(' · ');
    return Scaffold(
      backgroundColor: _suelo,
      body: SafeArea(
        child: Column(
          children: [
            cabeceraCheckin(context, titulo: j == null ? 'Juego de llaves' : aTexto(j['ubicacion']), subtitulo: subtitulo),
            Expanded(child: j != null ? _detalle(j) : CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)),
            if (revisar && editar)
              _pieDoble(
                izquierda: _botonClaro(key: const ValueKey('cl_editar'), texto: 'Editar', icono: Icons.edit_outlined, alTocar: _editar),
                derecha: _botonFuerte(key: const ValueKey('cl_hacer'), texto: 'Hacer checkin', icono: Icons.door_front_door_outlined, alTocar: _hacerCheckin),
              )
            else if (editar)
              botonDePieCheckin(key: const ValueKey('cl_editar'), texto: 'Editar', icono: Icons.edit_outlined, color: _azulBoton, alTocar: _editar)
            else if (revisar)
              botonDePieCheckin(key: const ValueKey('cl_hacer'), texto: 'Hacer checkin', icono: Icons.door_front_door_outlined, color: _azulBoton, alTocar: _hacerCheckin),
          ],
        ),
      ),
    );
  }

  Widget _fotoDePuerta(PuertaDelJuego p, {required bool llave}) {
    final url = llave ? p.fotoLlave : p.fotoPuerta;
    final rotulo = llave ? 'Su llave' : 'La puerta';
    final fotos = [
      if (p.fotoPuerta.isNotEmpty) (p.fotoPuerta, 'La puerta'),
      if (p.fotoLlave.isNotEmpty) (p.fotoLlave, 'Su llave, frente a la puerta'),
    ];
    return SizedBox(
      width: 104,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (url.isEmpty)
            FotoJuegoLlaves(foto: '', lado: 104, radio: 12)
          else
            Semantics(
              button: true,
              label: '$rotulo de ${p.nombre}. Ver la foto',
              child: GestureDetector(
                key: ValueKey('cl_puerta_${p.id}_${llave ? 'llave' : 'puerta'}'),
                onTap: () => verImagenes(
                  context,
                  [for (final f in fotos) NetworkImage(urlDelSitio(f.$1))],
                  inicial: llave && p.fotoPuerta.isNotEmpty ? 1 : 0,
                  titulo: p.nombre,
                  titulos: [for (final f in fotos) f.$2],
                ),
                child: ClipRRect(borderRadius: BorderRadius.circular(12), child: FotoDeRed(urlDelSitio(url), alto: 104, ancho: 104)),
              ),
            ),
          Padding(padding: const EdgeInsets.only(top: 4), child: Text(rotulo, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _gris))),
        ],
      ),
    );
  }

  Widget _detalle(Map<String, dynamic> j) {
    final foto = aTexto(j['foto']);
    final activo = aTexto(j['estado']) == 'activo';
    final puertas = puertasDelJuego(j);
    final revisiones = aListaDeMapas(j['revisiones']);
    final nota = aTexto(j['nota']).trim();
    final direccion = aTexto(j['direccion']);
    final datos = [
      ('Código', aTexto(j['codigo'])),
      ('Registró', aTexto(j['creado_por'])),
      ('Fecha', aTexto(j['creado'])),
    ].where((x) => x.$2.isNotEmpty).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
      children: [
        BloqueCheckin(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (foto.isNotEmpty) ...[
                Semantics(
                  button: true,
                  label: 'Ver la foto del juego',
                  child: GestureDetector(
                    onTap: () => verImagenes(context, [NetworkImage(urlDelSitio(foto))], titulo: aTexto(j['ubicacion'])),
                    child: ClipRRect(borderRadius: BorderRadius.circular(12), child: AspectRatio(aspectRatio: 16 / 10, child: FotoDeRed(urlDelSitio(foto)))),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(aTexto(j['ubicacion']), style: TextStyle(fontSize: 18, height: 1.2, fontWeight: FontWeight.w800, color: _tinta)),
                        if (direccion.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(direccion, style: TextStyle(fontSize: 13.5, height: 1.35, color: _gris))),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Sello(aTexto(j['estado_texto']).isEmpty ? (activo ? 'Activo' : 'Desincorporado') : aTexto(j['estado_texto']), activo ? tonoVerde : tonoGris),
                ],
              ),
              const SizedBox(height: 10),
              Text('🔑 ${llavesYPuertas(j)}', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: _suave, fontFeatures: _cifras)),
              if (aBool(j['puede_desincorporar']))
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: OutlinedButton.icon(
                    key: const ValueKey('cl_desincorporar'),
                    onPressed: _desincorporando ? null : _desincorporar,
                    style: OutlinedButton.styleFrom(foregroundColor: _rojo, side: BorderSide(color: _bordeAlerta)),
                    icon: const Icon(Icons.delete_outline_rounded, size: 19),
                    label: Text(_desincorporando ? 'Desincorporando…' : 'Desincorporar'),
                  ),
                ),
            ],
          ),
        ),
        if (puertas.isNotEmpty)
          BloqueCheckin(
            titulo: puertas.length == 1 ? 'La puerta' : 'Las puertas',
            lado: Text('${puertas.length}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _gris, fontFeatures: _cifras)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (k, p) in puertas.indexed)
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(border: k == 0 ? null : Border(top: BorderSide(color: _linea))),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p.nombre, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _tinta)),
                        const SizedBox(height: 8),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [_fotoDePuerta(p, llave: false), const SizedBox(width: 10), _fotoDePuerta(p, llave: true)],
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        if (nota.isNotEmpty) BloqueCheckin(titulo: 'Nota', child: Text(nota, style: TextStyle(fontSize: 14, height: 1.4, color: _tinta))),
        if (datos.isNotEmpty) BloqueCheckin(child: DatosCheckin(datos)),
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 2, 2, 8),
          child: Text('Revisiones (${revisiones.length})', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _tinta)),
        ),
        if (revisiones.isEmpty)
          Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text('Todavía nadie ha revisado este juego.', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: _gris)))
        else
          for (final f in revisiones)
            FilaCheckinLlaves(
              f: f,
              alTocar: () => Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => CheckinLlavesPantalla(api: widget.api, id: aInt(f['id']), alCambiar: _cargar))),
            ),
      ],
    );
  }
}
