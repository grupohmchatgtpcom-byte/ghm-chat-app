import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api.dart';
import '../estado/checkin_equipos_panel_estado.dart';
import '../modelos/fichas.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/checkin_equipos_comun.dart';
import '../ui/ficha_cambio_negociacion.dart' show colorDeHex;
import '../ui/ficha_comun.dart';
import 'checkin_equipos.dart';
import 'equipo_formulario.dart';
import 'visor_imagenes.dart';

// «Checkin equipos» de Mi panel (app 0.9.18, 4 nov 2026), como la página del chat web
// (`chat/checkin_equipos_panel.blade.php`): las auditorías con su paso del proceso, el inventario para quien lo ve, la
// auditoría entera con «Confirmar por Dirección» o «Verificar por presidencia», y el equipo con lo que trae.

Color get _suelo => pal.pantalla(pal.superficie);
Color get _papel => pal.tarjeta;
Color get _tinta => pal.tinta;
Color get _suave => pal.oscuro(const Color(0xFF334155));
Color get _gris => pal.oscuro(const Color(0xFF475569));
Color get _linea => pal.claro(const Color(0xFFE2E8F0));
Color get _rojo => pal.oscuro(const Color(0xFFB91C1C));
Color get _ambar => pal.oscuro(const Color(0xFFB45309));
Color get _verde => pal.oscuro(const Color(0xFF15803D));

const _azulBoton = Color(0xFF1D4ED8);
const _verdeBoton = Color(0xFF15803D);

const _cifras = [FontFeature.tabularFigures()];

Tono tonoDeProceso(String p) => switch (p) {
      'por_confirmar' => tonoAmbar,
      'por_verificar' => tonoAzul,
      'terminada' => tonoVerde,
      _ => tonoGris,
    };

Color _colorDe(Map<String, dynamic> m) => pal.oscuro(colorDeHex(aTexto(m['color']), _verdeBoton));

Widget _cabeceraDePantalla(BuildContext context, {required String titulo, String subtitulo = ''}) => Container(
      color: _papel,
      padding: const EdgeInsets.fromLTRB(4, 4, 14, 8),
      child: Row(
        children: [
          IconButton(tooltip: 'Volver', onPressed: () => Navigator.of(context).maybePop(), icon: Icon(Icons.arrow_back_rounded, color: _tinta)),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _tinta)),
                if (subtitulo.isNotEmpty) Text(subtitulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: _gris)),
              ],
            ),
          ),
        ],
      ),
    );

/// El botón grande del pie.
Widget _botonDePie({required Key key, required String texto, required IconData icono, required Color color, required VoidCallback? alTocar, bool ocupado = false}) => Material(
      color: _papel,
      elevation: 8,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: SizedBox(
          height: 50,
          width: double.infinity,
          child: FilledButton.icon(
            key: key,
            onPressed: alTocar,
            icon: ocupado ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white)) : Icon(icono, size: 20),
            label: Text(texto, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            style: FilledButton.styleFrom(backgroundColor: color, foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
          ),
        ),
      ),
    );

/// Dos botones en el pie: el secundario a la izquierda, como la web.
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

/// Un bloque blanco de los detalles, con su título si lo lleva.
class _Bloque extends StatelessWidget {
  const _Bloque({this.titulo = '', this.lado, required this.child});

  final String titulo;

  /// Lo que va a la derecha del título.
  final Widget? lado;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final derecha = lado;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: _papel, borderRadius: BorderRadius.circular(16), border: Border.all(color: _linea)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (titulo.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  Expanded(child: Text(titulo, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _tinta))),
                  if (derecha != null) ...[const SizedBox(width: 8), derecha],
                ],
              ),
            ),
          child,
        ],
      ),
    );
  }
}

/// Rótulo y valor, en dos columnas.
class _Datos extends StatelessWidget {
  const _Datos(this.datos);

  final List<(String, String)> datos;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (_, caja) => Wrap(
          spacing: 14,
          runSpacing: 10,
          children: [
            for (final d in datos)
              SizedBox(
                width: (caja.maxWidth - 14) / 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(d.$1, style: TextStyle(fontSize: 12.5, color: _gris)),
                    Text(d.$2, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: _tinta, fontFeatures: _cifras)),
                  ],
                ),
              ),
          ],
        ),
      );
}

/// Una auditoría en la lista: la persona, el equipo, el porcentaje y en qué paso va.
class TarjetaAuditoria extends StatelessWidget {
  const TarjetaAuditoria({super.key, required this.api, required this.f, required this.alTocar});

  final Api api;
  final Map<String, dynamic> f;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final hechos = aInt(f['hechos']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: _papel,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          key: ValueKey('ce_auditoria_${aInt(f['id'])}'),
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
                    CaraColaborador(api: api, foto: aTexto(f['cara']), nombre: aTexto(f['colaborador']), lado: 44),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(aTexto(f['colaborador']), style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: _tinta)),
                          Text(aTexto(f['equipo']), style: TextStyle(fontSize: 13, color: _gris)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text('${aInt(f['pct'])} %', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: _colorDe(f), fontFeatures: _cifras)),
                        Text(aTexto(f['estado']), style: TextStyle(fontSize: 12, color: _gris)),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Flexible(child: Sello(aTexto(f['proceso_texto']), tonoDeProceso(aTexto(f['proceso'])))),
                    const SizedBox(width: 8),
                    for (var k = 1; k <= 3; k++)
                      Container(
                        width: 16,
                        height: 4,
                        margin: const EdgeInsets.only(right: 3),
                        decoration: BoxDecoration(color: k <= hechos ? _verdeBoton : _linea, borderRadius: BorderRadius.circular(2)),
                      ),
                    const Spacer(),
                    Text(aTexto(f['fecha']), style: TextStyle(fontSize: 12.5, color: _gris, fontFeatures: _cifras)),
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

class CheckinEquiposPanelPantalla extends StatefulWidget {
  const CheckinEquiposPanelPantalla({super.key, required this.api, this.estado});

  final Api api;

  /// Para las pruebas.
  final CheckinEquiposPanelEstado? estado;

  @override
  State<CheckinEquiposPanelPantalla> createState() => _CheckinEquiposPanelPantallaState();
}

class _CheckinEquiposPanelPantallaState extends State<CheckinEquiposPanelPantalla> {
  late final CheckinEquiposPanelEstado _e = widget.estado ?? CheckinEquiposPanelEstado(widget.api);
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

  Future<void> _nueva() async {
    final hecha = await abrirCheckinEquipos(context, api: widget.api);
    if (hecha != null) await _e.recargar();
  }

  Future<void> _nuevoEquipo() async {
    final aviso = await abrirEquipoFormulario(context, api: widget.api);
    if (aviso == null || !mounted) return;
    avisoCorto(context, aviso);
    await _e.recargar();
  }

  Future<void> _abrirAuditoria(int id) async {
    var cambio = false;
    await Navigator.of(context).push<void>(MaterialPageRoute<void>(
      builder: (_) => AuditoriaEquipoPantalla(api: widget.api, id: id, alCambiar: () => cambio = true),
    ));
    if (cambio) await _e.recargar();
  }

  Future<void> _abrirEquipo(int id) async {
    await Navigator.of(context).push<void>(MaterialPageRoute<void>(
      builder: (_) => EquipoAuditadoPantalla(api: widget.api, id: id, puedeHacer: _e.puedeHacer),
    ));
    await _e.recargar();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _suelo,
      body: SafeArea(
        child: Column(
          children: [
            _cabeceraDePantalla(context, titulo: 'Checkin equipos'),
            Expanded(
              child: _e.cargando
                  ? const CargandoFicha()
                  : _e.error != null
                      ? CargandoFicha(error: _e.error, alReintentar: _e.abrir)
                      : RefreshIndicator(onRefresh: _e.recargar, child: _lista()),
            ),
            if (!_e.cargando && _e.error == null && _e.enEquipos && _e.puedeGestionar && _e.puedeHacer)
              _pieDoble(
                izquierda: _botonClaro(key: const ValueKey('ce_nueva'), texto: 'Nueva auditoría', icono: Icons.checklist_rounded, alTocar: _nueva),
                derecha: _botonFuerte(key: const ValueKey('ce_nuevo_equipo'), texto: 'Nuevo equipo', icono: Icons.add_rounded, alTocar: _nuevoEquipo),
              )
            else if (!_e.cargando && _e.error == null && _e.enEquipos && _e.puedeGestionar)
              _botonDePie(key: const ValueKey('ce_nuevo_equipo'), texto: 'Nuevo equipo', icono: Icons.add_rounded, color: _azulBoton, alTocar: _nuevoEquipo)
            else if (!_e.cargando && _e.error == null && _e.puedeHacer)
              _botonDePie(key: const ValueKey('ce_nueva'), texto: 'Nueva auditoría', icono: Icons.add_rounded, color: _azulBoton, alTocar: _nueva),
          ],
        ),
      ),
    );
  }

  Widget _lista() {
    final hijos = <Widget>[
      if (_e.veEquipos) _pestanas(),
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          key: const ValueKey('ce_buscar'),
          controller: _buscar,
          autocorrect: false,
          onChanged: _e.buscar,
          decoration: InputDecoration(
            hintText: _e.enEquipos ? 'Equipo, serial o responsable' : 'Colaborador, equipo o código',
            prefixIcon: const Icon(Icons.search_rounded),
            isDense: true,
            filled: true,
            fillColor: _papel,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: _linea)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: _linea)),
          ),
        ),
      ),
      if (!_e.enEquipos) _chipsProceso(),
      _chipsTipo(),
      const SizedBox(height: 10),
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
            Expanded(child: _pestana('Auditorías', !_e.enEquipos, false)),
            Expanded(child: _pestana('Equipos', _e.enEquipos, true)),
          ],
        ),
      );

  Widget _pestana(String t, bool on, bool equipos) => Semantics(
        button: true,
        selected: on,
        child: GestureDetector(
          key: ValueKey('ce_tab_$t'),
          onTap: () {
            _buscar.clear();
            _e.cambiarLista(equipos);
          },
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOut,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: on ? _papel : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              boxShadow: on ? const [BoxShadow(color: Color(0x14000000), blurRadius: 3, offset: Offset(0, 1))] : null,
            ),
            child: Text(t, style: TextStyle(fontSize: 14, fontWeight: on ? FontWeight.w800 : FontWeight.w600, color: on ? _tinta : _gris)),
          ),
        ),
      );

  Widget _chip({required Key key, required String texto, required bool on, required VoidCallback alTocar, int? numero, bool resaltar = false, IconData? icono}) => Padding(
        padding: const EdgeInsets.only(right: 6),
        child: Semantics(
          button: true,
          selected: on,
          child: Material(
            color: on ? _azulBoton : _papel,
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              key: key,
              borderRadius: BorderRadius.circular(18),
              onTap: alTocar,
              child: Container(
                constraints: const BoxConstraints(minHeight: 36),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), border: Border.all(color: on ? _azulBoton : _linea)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icono != null) Padding(padding: const EdgeInsets.only(right: 5), child: Icon(icono, size: 16, color: on ? Colors.white : _suave)),
                    Text(texto, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: on ? Colors.white : _tinta)),
                    if (numero != null)
                      Padding(
                        padding: const EdgeInsets.only(left: 5),
                        child: Text('$numero', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: on ? Colors.white : (resaltar && numero > 0 ? _ambar : _gris), fontFeatures: _cifras)),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

  Widget _tira(List<Widget> chips) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: chips)),
      );

  /// Primero lo que espera a alguien, como la web.
  Widget _chipsProceso() {
    final c = _e.cuentas;
    final orden = ['por_confirmar', 'por_verificar', 'terminada', 'borrador'];
    final textos = {for (final p in _e.procesos) p.clave: p.texto};
    return _tira([
      _chip(key: const ValueKey('ce_proceso_todas'), texto: 'Todas', numero: c == null ? null : _e.total, on: _e.proceso.isEmpty, alTocar: () => _e.filtrarProceso('')),
      for (final k in orden)
        if (textos[k] != null)
          _chip(
            key: ValueKey('ce_proceso_$k'),
            texto: textos[k]!,
            numero: c?[k] ?? (c == null ? null : 0),
            resaltar: k.startsWith('por_'),
            on: _e.proceso == k,
            alTocar: () => _e.filtrarProceso(k),
          ),
    ]);
  }

  Widget _chipsTipo() => _tira([
        _chip(key: const ValueKey('ce_tipo_todos'), texto: 'Todos', on: _e.tipo.isEmpty, alTocar: () => _e.filtrarTipo('')),
        for (final t in _e.tipos) _chip(key: ValueKey('ce_tipo_${t.clave}'), texto: t.nombre, icono: iconoDeEquipo(t.clave), on: _e.tipo == t.clave, alTocar: () => _e.filtrarTipo(t.clave)),
      ]);

  Widget _vacio(String titulo, String texto, {VoidCallback? reintentar}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 16),
        child: Column(
          children: [
            Text(titulo, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _tinta)),
            const SizedBox(height: 4),
            Text(texto, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, height: 1.35, color: _gris)),
            if (reintentar != null) Padding(padding: const EdgeInsets.only(top: 10), child: OutlinedButton(onPressed: reintentar, child: const Text('Reintentar'))),
          ],
        ),
      );

  List<Widget> _esqueleto() => [
        for (var k = 0; k < 3; k++)
          Container(height: 96, margin: const EdgeInsets.only(bottom: 10), decoration: BoxDecoration(color: _linea, borderRadius: BorderRadius.circular(16))),
      ];

  List<Widget> _filas() {
    if (_e.falloLista) return [_vacio('No se pudo cargar', 'Revisa la conexión.', reintentar: _e.recargar)];
    if (_e.enEquipos) {
      final eqs = _e.equipos;
      if (_e.cargandoLista && eqs == null) return _esqueleto();
      if (eqs == null || eqs.isEmpty) return [_vacio('Ningún equipo con esos filtros', 'Prueba quitando alguno.')];
      return [for (final q in eqs) _equipo(q)];
    }
    if (_e.cargandoLista && _e.filas.isEmpty) return _esqueleto();
    if (_e.filas.isEmpty) {
      final filtrada = _e.q.isNotEmpty || _e.proceso.isNotEmpty || _e.tipo.isNotEmpty;
      return [_vacio(filtrada ? 'Ninguna auditoría con esos filtros' : 'Todavía no hay auditorías', filtrada ? 'Prueba quitando alguno.' : 'Las que se hagan salen aquí.')];
    }
    return [
      for (final f in _e.filas) TarjetaAuditoria(api: widget.api, f: f, alTocar: () => _abrirAuditoria(aInt(f['id']))),
      if (_e.mas)
        Center(
          child: TextButton(key: const ValueKey('ce_mas'), onPressed: _e.cargandoLista ? null : _e.verMas, child: Text(_e.cargandoLista ? 'Cargando…' : 'Ver más')),
        ),
    ];
  }

  Widget _equipo(Map<String, dynamic> q) {
    final u = q['ultima'] is Map ? aMapa(q['ultima']) : null;
    final codigo = aTexto(q['codigo']).isEmpty ? aTexto(q['tipo_nombre']) : aTexto(q['codigo']);
    final inactivo = aTexto(q['estado']) != 'activo';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: _papel,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          key: ValueKey('ce_equipo_${aInt(q['id'])}'),
          borderRadius: BorderRadius.circular(16),
          onTap: () => _abrirEquipo(aInt(q['id'])),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: _linea)),
            child: Row(
              children: [
                FotoEquipo(foto: aTexto(q['foto']), tipo: aTexto(q['tipo'])),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(aTexto(q['nombre']), style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: _tinta)),
                      Text(aTexto(q['responsable']).isEmpty ? 'Sin responsable' : aTexto(q['responsable']), style: TextStyle(fontSize: 13, color: _gris)),
                      Text('$codigo${inactivo ? ' · ${aTexto(q['estado_texto'])}' : ''}', style: TextStyle(fontSize: 13, color: _gris)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (u != null)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('${aInt(u['pct'])} %', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: _colorDe(u), fontFeatures: _cifras)),
                      Text(aTexto(u['fecha']), style: TextStyle(fontSize: 12, color: _gris, fontFeatures: _cifras)),
                    ],
                  )
                else
                  const Sello('Sin auditar', tonoGris),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// La auditoría entera, con sus pasos y lo que puede hacer quien mira. También se abre desde la ficha del chat.
class AuditoriaEquipoPantalla extends StatefulWidget {
  const AuditoriaEquipoPantalla({super.key, required this.api, required this.id, this.alCambiar});

  final Api api;
  final int id;

  /// Se confirmó o se verificó: la lista de detrás ya no dice lo mismo.
  final VoidCallback? alCambiar;

  @override
  State<AuditoriaEquipoPantalla> createState() => _AuditoriaEquipoPantallaState();
}

class _AuditoriaEquipoPantallaState extends State<AuditoriaEquipoPantalla> {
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
      final d = await widget.api.get('/mi-panel/checkin-equipos/${widget.id}');
      if (mounted) setState(() => _d = d);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.sinRed ? '${e.avisoCorto}. Toca para reintentar.' : e.mensaje);
    }
  }

  Future<void> _paso(String accion) async {
    if (_enviando) return;
    setState(() => _enviando = true);
    try {
      final r = await widget.api.post('/mi-panel/checkin-equipos/${widget.id}/$accion');
      if (!mounted) return;
      if (r['ok'] == false) {
        avisoCorto(context, aTexto(r['msg']).isEmpty ? 'No se pudo.' : aTexto(r['msg']), mal: true);
      } else {
        HapticFeedback.lightImpact();
        setState(() => _d = aMapa(r['auditoria']));
        widget.alCambiar?.call();
        avisoCorto(context, const {
              'finalizar': 'Finalizada. Sigue la confirmación de Dirección.',
              'confirmar': 'Confirmada. Sigue la verificación de presidencia.',
              'verificar': 'Verificada: la auditoría quedó terminada.',
            }[accion] ??
            'Listo.');
      }
    } on ApiError catch (e) {
      if (mounted) avisoCorto(context, e.sinRed ? 'Sin conexión: no se guardó. Vuelve a intentarlo.' : e.mensaje, mal: true);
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
            _cabeceraDePantalla(
              context,
              titulo: d == null ? 'Auditoría' : aTexto(d['codigo']),
              subtitulo: d == null ? '' : '${aTexto(d['equipo'])} · ${aTexto(d['tipo_nombre'])}',
            ),
            Expanded(child: d != null ? _detalle(d) : CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)),
            if (d != null && aBool(d['puede_finalizar']))
              _botonDePie(key: const ValueKey('ce_finalizar'), texto: 'Finalizar auditoría', icono: Icons.check_rounded, color: _verdeBoton, ocupado: _enviando, alTocar: _enviando ? null : () => _paso('finalizar')),
            if (d != null && aBool(d['puede_confirmar']))
              _botonDePie(key: const ValueKey('ce_confirmar'), texto: 'Confirmar por Dirección', icono: Icons.check_rounded, color: _verdeBoton, ocupado: _enviando, alTocar: _enviando ? null : () => _paso('confirmar')),
            if (d != null && aBool(d['puede_verificar']))
              _botonDePie(key: const ValueKey('ce_verificar'), texto: 'Verificar por presidencia', icono: Icons.check_rounded, color: _verdeBoton, ocupado: _enviando, alTocar: _enviando ? null : () => _paso('verificar')),
          ],
        ),
      ),
    );
  }

  Widget _detalle(Map<String, dynamic> d) {
    final secciones = aListaDeMapas(d['secciones']);
    final conFoto = [
      for (final s in secciones)
        for (final r in aListaDeMapas(s['respuestas']))
          if (aTexto(r['foto']).isNotEmpty) r,
    ];
    final datos = [
      ('Responsable', aTexto(d['colaborador'])),
      (aTexto(d['serial_rotulo']), aTexto(d['serie'])),
      ('Código', aTexto(d['codigo_activo'])),
      ('Línea', aTexto(d['linea'])),
      ('Inspector', aTexto(d['inspector'])),
      ('Fecha', '${aTexto(d['fecha'])} ${aTexto(d['hora'])}'.trim()),
    ].where((x) => x.$1.isNotEmpty && x.$2.isNotEmpty).toList();
    final observacion = aTexto(d['observacion_final']);
    final pct = aInt(d['pct']);
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
      children: [
        _Bloque(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text('$pct %', style: TextStyle(fontSize: 40, height: 1, fontWeight: FontWeight.w900, letterSpacing: -1.1, color: _colorDe(d), fontFeatures: _cifras)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Sello(aTexto(d['estado']), tonoGris),
                        const SizedBox(height: 3),
                        Text('${aInt(d['total'])} de ${aInt(d['maximo'])} puntos', style: TextStyle(fontSize: 13.5, color: _gris, fontFeatures: _cifras)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: (pct / 100).clamp(0.0, 1.0), minHeight: 8, color: _colorDe(d), backgroundColor: _linea)),
            ],
          ),
        ),
        _Bloque(
          titulo: 'Proceso',
          lado: Sello(aTexto(d['proceso_texto']), tonoDeProceso(aTexto(d['proceso']))),
          child: _Pasos(pasos: aListaDeMapas(d['pasos'])),
        ),
        if (datos.isNotEmpty) _Bloque(child: _Datos(datos)),
        if (observacion.isNotEmpty) _Bloque(titulo: 'Observación final', child: Text(observacion, style: TextStyle(fontSize: 14, height: 1.4, color: _tinta))),
        for (final s in secciones) _seccion(s, conFoto),
      ],
    );
  }

  Widget _seccion(Map<String, dynamic> s, List<Map<String, dynamic>> conFoto) {
    final respuestas = aListaDeMapas(s['respuestas']);
    final prohibidas = aBool(s['prohibidas']);
    final n = respuestas.length;
    return _Bloque(
      titulo: aTexto(s['seccion']),
      lado: Text(
        prohibidas ? '$n ${n == 1 ? 'encontrada' : 'encontradas'}' : '${aInt(s['obtenidos'])} de ${aInt(s['maximo'])}',
        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: prohibidas ? _rojo : _gris, fontFeatures: _cifras),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (k, r) in respuestas.indexed) _respuesta(r, conFoto, primera: k == 0),
        ],
      ),
    );
  }

  Widget _respuesta(Map<String, dynamic> r, List<Map<String, dynamic>> conFoto, {required bool primera}) {
    final puntos = aInt(r['puntos']);
    final color = puntos >= 10 ? _verde : (puntos == 0 ? _rojo : _ambar);
    final obs = aTexto(r['observacion']);
    final foto = aTexto(r['foto']);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(border: primera ? null : Border(top: BorderSide(color: _linea))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Text(aTexto(r['pregunta']), style: TextStyle(fontSize: 14, height: 1.3, color: _tinta))),
              const SizedBox(width: 10),
              if (aBool(r['prohibida'])) const Sello('No autorizada', tonoRojo) else Text('$puntos/10', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: color, fontFeatures: _cifras)),
            ],
          ),
          if (obs.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(obs, style: TextStyle(fontSize: 13, height: 1.35, color: _gris))),
          if (foto.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Semantics(
                  button: true,
                  label: 'Ver la foto de ${aTexto(r['pregunta'])}',
                  child: GestureDetector(
                    onTap: () => verImagenes(
                      context,
                      [for (final x in conFoto) NetworkImage(urlDelSitio(aTexto(x['foto'])))],
                      inicial: conFoto.indexOf(r),
                      titulo: 'Fotos de la auditoría',
                      titulos: [for (final x in conFoto) aTexto(x['pregunta'])],
                    ),
                    child: ClipRRect(borderRadius: BorderRadius.circular(10), child: FotoDeRed(urlDelSitio(foto), alto: 96, ancho: 96)),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Los pasos del proceso: lo hecho con quién y cuándo, lo que sigue resaltado.
class _Pasos extends StatelessWidget {
  const _Pasos({required this.pasos});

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
                      Text(aTexto(p['titulo']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _tinta)),
                      Text(_texto(p, k), style: TextStyle(fontSize: 13, color: _gris)),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  static String _texto(Map<String, dynamic> p, int k) {
    if (!aBool(p['hecho'])) return k == 0 ? 'Todavía es un borrador' : 'Pendiente';
    return [aTexto(p['quien']), aTexto(p['cuando'])].where((t) => t.isNotEmpty).join(' · ');
  }
}

/// El equipo: quién lo tiene, sus datos y fotos, lo que trae y sus auditorías.
class EquipoAuditadoPantalla extends StatefulWidget {
  const EquipoAuditadoPantalla({super.key, required this.api, required this.id, this.puedeHacer});

  final Api api;
  final int id;

  /// Si puede auditarlo. Null llegando por una ficha: se le pregunta al servidor.
  final bool? puedeHacer;

  @override
  State<EquipoAuditadoPantalla> createState() => _EquipoAuditadoPantallaState();
}

class _EquipoAuditadoPantallaState extends State<EquipoAuditadoPantalla> {
  Map<String, dynamic>? _q;
  String? _error;
  late bool _puedeHacer = widget.puedeHacer ?? false;

  @override
  void initState() {
    super.initState();
    _cargar();
    if (widget.puedeHacer == null) _preguntarPermiso();
  }

  Future<void> _preguntarPermiso() async {
    try {
      final r = await widget.api.get('/mi-panel/checkin-equipos/inicio');
      if (mounted) setState(() => _puedeHacer = aBool(r['puede_hacer']));
    } on ApiError {
      // Sin saberlo, sin el botón: el detalle se ve igual.
    }
  }

  Future<void> _editar() async {
    final aviso = await abrirEquipoFormulario(context, api: widget.api, id: widget.id);
    if (aviso == null || !mounted) return;
    avisoCorto(context, aviso);
    await _cargar();
  }

  Future<void> _cargar() async {
    setState(() => _error = null);
    try {
      final q = await widget.api.get('/mi-panel/checkin-equipos/equipos/${widget.id}');
      if (mounted) setState(() => _q = q);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.sinRed ? '${e.avisoCorto}. Toca para reintentar.' : e.mensaje);
    }
  }

  Future<void> _auditar() async {
    final hecha = await abrirCheckinEquipos(context, api: widget.api, equipo: widget.id);
    if (hecha != null && mounted) await _cargar();
  }

  @override
  Widget build(BuildContext context) {
    final q = _q;
    final codigo = aTexto(q?['codigo']);
    return Scaffold(
      backgroundColor: _suelo,
      body: SafeArea(
        child: Column(
          children: [
            _cabeceraDePantalla(
              context,
              titulo: q == null ? 'Equipo' : aTexto(q['nombre']),
              subtitulo: q == null ? '' : '${aTexto(q['tipo_nombre'])}${codigo.isEmpty ? '' : ' · $codigo'}',
            ),
            Expanded(child: q != null ? _detalle(q) : CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)),
            if (q != null && aBool(q['editable']) && _puedeHacer && aBool(q['auditable']))
              _pieDoble(
                izquierda: _botonClaro(key: const ValueKey('ce_editar'), texto: 'Editar', icono: Icons.edit_outlined, alTocar: _editar),
                derecha: _botonFuerte(key: const ValueKey('ce_auditar'), texto: 'Auditar', icono: Icons.checklist_rounded, alTocar: _auditar),
              )
            else if (q != null && aBool(q['editable']))
              _botonDePie(key: const ValueKey('ce_editar'), texto: 'Editar', icono: Icons.edit_outlined, color: _azulBoton, alTocar: _editar)
            else if (q != null && _puedeHacer && aBool(q['auditable']))
              _botonDePie(key: const ValueKey('ce_auditar'), texto: 'Auditar este equipo', icono: Icons.checklist_rounded, color: _azulBoton, alTocar: _auditar),
          ],
        ),
      ),
    );
  }

  Widget _detalle(Map<String, dynamic> q) {
    final activo = aTexto(q['estado']) == 'activo';
    final datos = [
      for (final d in (q['datos'] is List ? q['datos'] as List : const []))
        if (d is List && d.length >= 2) (aTexto(d[0]), aTexto(d[1])),
    ];
    final fotos = aListaDeMapas(q['fotos']);
    final trae = aListaDeMapas(q['trae']);
    final apps = q['apps'] is List ? [for (final a in q['apps'] as List) aTexto(a)] : const <String>[];
    final palabra = aTexto(q['palabra']);
    final observaciones = aTexto(q['observaciones']);
    final auditorias = aListaDeMapas(q['auditorias']);
    final responsable = aTexto(q['responsable']);
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
      children: [
        _Bloque(
          child: Row(
            children: [
              FotoEquipo(foto: aTexto(q['foto']), tipo: aTexto(q['tipo'])),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(responsable.isEmpty ? 'Sin responsable' : responsable, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: _tinta)),
                    Text(aTexto(q['cargo']).isEmpty ? aTexto(q['tipo_nombre']) : aTexto(q['cargo']), style: TextStyle(fontSize: 13, color: _gris)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Sello(aTexto(q['estado_texto']), activo ? tonoVerde : tonoGris),
            ],
          ),
        ),
        if (datos.isNotEmpty) _Bloque(child: _Datos(datos)),
        if (fotos.isNotEmpty)
          _Bloque(
            titulo: 'Fotos',
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (k, f) in fotos.indexed)
                  SizedBox(
                    width: 96,
                    child: GestureDetector(
                      onTap: () => verImagenes(
                        context,
                        [for (final x in fotos) NetworkImage(urlDelSitio(aTexto(x['url'])))],
                        inicial: k,
                        titulo: aTexto(q['nombre']),
                        titulos: [for (final x in fotos) aTexto(x['rotulo'])],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ClipRRect(borderRadius: BorderRadius.circular(10), child: FotoDeRed(urlDelSitio(aTexto(f['url'])), alto: 96, ancho: 96)),
                          Padding(padding: const EdgeInsets.only(top: 3), child: Text(aTexto(f['rotulo']), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: _gris))),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        if (trae.isNotEmpty)
          _Bloque(
            titulo: 'Lo que trae',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (k, t) in trae.indexed)
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(border: k == 0 ? null : Border(top: BorderSide(color: _linea))),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(aTexto(t['nombre']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _tinta)),
                              if (aTexto(t['detalle']).isNotEmpty) Text(aTexto(t['detalle']), style: TextStyle(fontSize: 12.5, color: _gris)),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(aTexto(t['estado']), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _suave)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        if (apps.isNotEmpty)
          _Bloque(
            titulo: '$palabra autorizad${palabra.startsWith('Aplic') ? 'a' : 'o'}s',
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [for (final a in apps) Pastilla(a, fondo: const Color(0xFFEFF6FF), letra: const Color(0xFF1D4ED8))],
            ),
          ),
        if (observaciones.isNotEmpty) _Bloque(titulo: 'Observaciones', child: Text(observaciones, style: TextStyle(fontSize: 14, height: 1.4, color: _tinta))),
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 2, 2, 8),
          child: Text('Auditorías (${auditorias.length})', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _tinta)),
        ),
        if (auditorias.isEmpty)
          Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text('Todavía nadie ha auditado este equipo.', textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: _gris)))
        else
          for (final f in auditorias)
            TarjetaAuditoria(
              api: widget.api,
              f: f,
              alTocar: () => Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => AuditoriaEquipoPantalla(api: widget.api, id: aInt(f['id']), alCambiar: _cargar))),
            ),
      ],
    );
  }
}
