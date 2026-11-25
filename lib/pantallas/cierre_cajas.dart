import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api.dart';
import '../modelos/fichas.dart' show urlDelSitio;
import '../modelos/mensaje.dart' show formatoMonto;
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/apariencia.dart';
import '../ui/cierre_caja_comun.dart';
import '../ui/ficha_comun.dart';
import '../ui/tema.dart';

/// Lo que devuelve: el texto del servidor si se recibió, devolvió o verificó algún cierre, o null.
Future<String?> abrirCierreCajas(BuildContext context, {required Api api, required int conv}) {
  return Navigator.of(context).push<String>(MaterialPageRoute<String>(builder: (_) => CierreCajasPantalla(api: api, conv: conv)));
}

/// Los caracteres que pide «Devolver» en la observación (`Revision::OBS_DEVOLVER_MIN`).
const obsDevolverMin = 10;

const _verde = Color(0xFF13753C);
const _teal = Color(0xFF0F766E);
const _ambar = Color(0xFF93540A);
const _rojo = Color(0xFFB42318);

Color colorDiferencia(String c) => switch (c) { 'mal' => _rojo, 'aviso' => _ambar, _ => _verde };

const _titulosGrupo = {'operaciones': 'Del POS y tasas', 'dolares': 'En dólares', 'bolivares': 'En bolívares', 'ajustes': 'Ajustes'};

/// «Cierre de cajas» (`caja_tienda/chat.blade.php`): los cierres por recibir, por verificar (Flujo de caja), devueltos y
/// el historial de recibidos/verificados, contra los MISMOS endpoints (`CajaTiendaRevisionController`). Los montos llegan ya
/// escritos («$ 100,00»): se enseñan tal cual, nunca se leen.
class CierreCajasPantalla extends StatefulWidget {
  const CierreCajasPantalla({super.key, required this.api, required this.conv});

  final Api api;
  final int conv;

  @override
  State<CierreCajasPantalla> createState() => _CierreCajasPantallaState();
}

class _CierreCajasPantallaState extends State<CierreCajasPantalla> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 4, vsync: this)..addListener(_alCambiarPestana);
  Map<String, dynamic>? _lista;
  Map<String, dynamic>? _recibidos;
  String? _error;
  bool _cargando = false;
  bool _pestanaInicialAplicada = false;
  final _buscar = TextEditingController();
  String _modo = 'mes';
  DateTime _dia = DateTime.now();
  DateTimeRange? _rango;
  String? _ultimoMsg;

  bool get _puedeRecibirPerm {
    final p = aMapa(_lista?['permisos']);
    return p.containsKey('recibir') ? aBool(p['recibir']) : true;
  }

  bool get _puedeVerificarPerm => aBool(aMapa(_lista?['permisos'])['verificar']);

  String get _subtitulo {
    if (_lista == null) return 'Revisa y recibe los cierres de las tiendas';
    if (_puedeRecibirPerm && _puedeVerificarPerm) return 'Recibe, devuelve o verifica y procesa al flujo de caja';
    if (!_puedeRecibirPerm && _puedeVerificarPerm) return 'Verifica y procesa los cierres recibidos al flujo de caja';
    return 'Revisa y recibe los cierres de las tiendas';
  }

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _buscar.dispose();
    super.dispose();
  }

  void _alCambiarPestana() {
    if (!_tabs.indexIsChanging && _tabs.index == 3 && _recibidos == null) _cargarRecibidos();
    setState(() {});
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final r = exigirExito(await widget.api.get('/caja-tienda/chat/lista'));
      if (!mounted) return;
      final permisos = aMapa(r['permisos']);
      final puedeRec = permisos.containsKey('recibir') ? aBool(permisos['recibir']) : true;
      final puedeVer = aBool(permisos['verificar']);
      final debeIrAVerificar = !_pestanaInicialAplicada && !puedeRec && puedeVer;
      _pestanaInicialAplicada = true;
      setState(() {
        _lista = r;
        _cargando = false;
      });
      if (debeIrAVerificar && _tabs.index != 1) {
        _tabs.index = 1;
      }
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _error = e.status == 403 ? 'Tu rol no puede revisar o verificar cierres de caja.' : (e.sinRed ? 'Sin conexión: revisa la red y vuelve a intentarlo.' : e.mensaje);
      });
    }
  }

  String _ymd(DateTime d) => '${d.year}-${'${d.month}'.padLeft(2, '0')}-${'${d.day}'.padLeft(2, '0')}';

  Future<void> _cargarRecibidos() async {
    final (desde, hasta) = switch (_modo) {
      'dia' => (_ymd(_dia), _ymd(_dia)),
      'rango' when _rango != null => (_ymd(_rango!.start), _ymd(_rango!.end)),
      _ => (_ymd(DateTime(_dia.year, _dia.month, 1)), _ymd(DateTime(_dia.year, _dia.month + 1, 0))),
    };
    setState(() => _cargando = true);
    try {
      final r = exigirExito(await widget.api.get('/caja-tienda/chat/lista', query: {'ver': 'recibidos', 'desde': desde, 'hasta': hasta}));
      if (!mounted) return;
      setState(() {
        _recibidos = r;
        _cargando = false;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _cargando = false);
      avisoCorto(context, e.sinRed ? 'Sin conexión.' : e.mensaje, mal: true);
    }
  }

  bool _coincide(Map<String, dynamic> f) {
    final q = _buscar.text.trim().toLowerCase();
    if (q.isEmpty) return true;
    return '${aTexto(f['tiendas'])} ${aTexto(f['cajero'])} #${aInt(f['id'])}'.toLowerCase().contains(q);
  }

  Future<void> _abrir(int id) async {
    final msg = await Navigator.of(context).push<String>(MaterialPageRoute<String>(
      builder: (_) => CierrePantalla(api: widget.api, id: id, conv: widget.conv),
    ));
    if (msg == null || !mounted) return;
    _ultimoMsg = msg;
    avisoCorto(context, msg);
    _cargar();
    if (_recibidos != null) _cargarRecibidos();
  }

  @override
  Widget build(BuildContext context) {
    final l = _lista;
    final pendientesRaw = aListaDeMapas(l?['pendientes']);
    final porVerificarRaw = aListaDeMapas(l?['por_verificar']);
    final devueltosRaw = aListaDeMapas(l?['devueltos']);

    final pendientes = pendientesRaw.where(_coincide).toList();
    final porVerificar = porVerificarRaw.where(_coincide).toList();
    final devueltos = devueltosRaw.where(_coincide).toList();
    final resaltarVerificar = _puedeVerificarPerm && porVerificarRaw.isNotEmpty;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_ultimoMsg);
      },
      child: Scaffold(
        backgroundColor: pal.pantalla(pal.superficie),
        appBar: AppBar(
          backgroundColor: pal.fondo,
          surfaceTintColor: Colors.white,
          foregroundColor: pal.tinta,
          titleSpacing: 0,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Cierre de cajas', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              Text(_subtitulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: pal.gris)),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Actualizar',
              onPressed: _cargando ? null : () => _tabs.index == 3 ? _cargarRecibidos() : _cargar(),
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
          bottom: TabBar(
            controller: _tabs,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            labelColor: pal.oscuro(azulGhm),
            indicatorColor: azulGhm,
            unselectedLabelColor: pal.gris,
            tabs: [
              Tab(text: l == null ? 'Por recibir' : 'Por recibir · ${pendientesRaw.length}'),
              Tab(
                child: Text(
                  l == null ? 'Verificar' : 'Verificar · ${porVerificarRaw.length}',
                  style: resaltarVerificar ? TextStyle(color: pal.oscuro(_teal), fontWeight: FontWeight.w800) : null,
                ),
              ),
              Tab(text: l == null ? 'Devueltos' : 'Devueltos · ${devueltosRaw.length}'),
              const Tab(text: 'Historial'),
            ],
          ),
        ),
        body: l == null
            ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar)
            : Column(
                children: [
                  if (_cargando) const LinearProgressIndicator(minHeight: 2),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                    child: TextField(
                      controller: _buscar,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: 'Buscar tienda, cajero o #',
                        prefixIcon: const Icon(Icons.search_rounded),
                        isDense: true,
                        filled: true,
                        fillColor: pal.tarjeta,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
                        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
                      ),
                    ),
                  ),
                  Expanded(
                    child: TabBarView(
                      controller: _tabs,
                      children: [
                        _listaDe(pendientes, const ('✨', 'Todo recibido', 'No hay cierres esperando.')),
                        _listaDe(porVerificar, const ('✅', 'Nada pendiente por verificar', 'Todos los cierres recibidos ya fueron verificados.'), enPorVerificar: true),
                        _listaDe(devueltos, const ('👌', 'Ningún cierre devuelto', 'Los que devuelvas salen aquí hasta que la tienda los corrija.')),
                        _pestanaRecibidos(),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _listaDe(List<Map<String, dynamic>> filas, (String, String, String) vacio, {bool enPorVerificar = false}) {
    return RefreshIndicator(
      onRefresh: _cargar,
      child: filas.isEmpty
          ? ListView(children: [_Vacio(icono: vacio.$1, titulo: vacio.$2, texto: _buscar.text.trim().isEmpty ? vacio.$3 : 'Nada coincide con esa búsqueda.')])
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
              itemCount: filas.length,
              itemBuilder: (context, i) => _FilaCierre(
                f: filas[i],
                enPorVerificar: enPorVerificar,
                alTocar: () => _abrir(aInt(filas[i]['id'])),
              ),
            ),
    );
  }

  Widget _pestanaRecibidos() {
    final r = _recibidos;
    final filas = aListaDeMapas(r?['recibidos']).where(_coincide).toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 4),
          child: Row(
            children: [
              for (final m in const [('dia', 'Día'), ('mes', 'Mes'), ('rango', 'Rango')]) ...[
                ChoiceChip(
                  label: Text(m.$2),
                  selected: _modo == m.$1,
                  onSelected: (_) async {
                    if (m.$1 == 'rango') {
                      final hoy = DateTime.now();
                      final rango = await showDateRangePicker(context: context, firstDate: DateTime(hoy.year - 2), lastDate: hoy, initialDateRange: _rango);
                      if (rango == null) return;
                      _rango = rango;
                    } else if (m.$1 == 'dia') {
                      final d = await showDatePicker(context: context, firstDate: DateTime(_dia.year - 2), lastDate: DateTime.now(), initialDate: _dia);
                      if (d == null) return;
                      _dia = d;
                    }
                    setState(() => _modo = m.$1);
                    _cargarRecibidos();
                  },
                ),
                const SizedBox(width: 6),
              ],
            ],
          ),
        ),
        if (r != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 4),
            child: Row(
              children: [
                Expanded(child: Text('${filas.length} cierre${filas.length == 1 ? '' : 's'} recibido${filas.length == 1 ? '' : 's'}', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: pal.tinta2))),
                Text('Cobrado \$ ${aTexto(r['total'])}', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: pal.oscuro(_verde))),
              ],
            ),
          ),
        Expanded(
          child: r == null
              ? const CargandoFicha()
              : RefreshIndicator(
                  onRefresh: _cargarRecibidos,
                  child: filas.isEmpty
                      ? ListView(children: const [_Vacio(icono: '🗓️', titulo: 'Nada recibido en esas fechas', texto: 'Cambia el día, el mes o el rango.')])
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
                          itemCount: filas.length,
                          itemBuilder: (context, i) => _FilaCierre(
                            f: filas[i],
                            enHistorial: true,
                            alTocar: () => _abrir(aInt(filas[i]['id'])),
                          ),
                        ),
                ),
        ),
      ],
    );
  }
}

class _FilaCierre extends StatelessWidget {
  const _FilaCierre({required this.f, required this.alTocar, this.enPorVerificar = false, this.enHistorial = false});

  final Map<String, dynamic> f;
  final VoidCallback alTocar;
  final bool enPorVerificar;
  final bool enHistorial;

  @override
  Widget build(BuildContext context) {
    final color = colorDiferencia(aTexto(f['color']));
    final recPor = aTexto(f['recibido_por']);
    final recEn = aTexto(f['recibido_en']);
    final verPor = aTexto(f['verificado_por']);
    final verEn = aTexto(f['verificado_en']);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: alTocar,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('#${aInt(f['id'])}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.gris)),
                    const SizedBox(width: 8),
                    Expanded(child: Text('${aTexto(f['dia'])} ${aTexto(f['fecha'])}', style: TextStyle(fontSize: 13, color: pal.gris))),
                    Text('\$ ${aTexto(f['total'])}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
                  ],
                ),
                const SizedBox(height: 4),
                Text(aTexto(f['tiendas']).isEmpty ? 'Sin tienda' : aTexto(f['tiendas']), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: pal.tinta)),
                Text('${aTexto(f['cajero'])} · ${aInt(f['n_cajas'])} caja${aInt(f['n_cajas']) == 1 ? '' : 's'}', style: TextStyle(fontSize: 12.5, color: pal.gris)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    Pastilla('Diferencia ${aTexto(f['diferencia'])}', fondo: color.withValues(alpha: 0.1), letra: color),
                    Pastilla('${aInt(f['campos'])} montos · ${aInt(f['soportes'])} soportes', fondo: const Color(0xFFF1F5F9), letra: pal.gris),
                    if (f['corregido'] == true) const Pastilla('✏️ Corregido', fondo: Color(0xFFFFF4E2), letra: _ambar),
                    if (aTexto(f['devuelto_por']).isNotEmpty) Pastilla('↩ Devuelto por ${aTexto(f['devuelto_por'])}', fondo: const Color(0xFFFDEEED), letra: _rojo),
                    if (recPor.isNotEmpty) Pastilla('✓ $recPor${recEn.isEmpty ? '' : ' · $recEn'}', fondo: const Color(0xFFE7F6ED), letra: _verde),
                    if (verPor.isNotEmpty)
                      Pastilla('✓ Verificado · $verPor${verEn.isEmpty ? '' : ' · $verEn'}', fondo: const Color(0xFFE6F7F5), letra: _teal)
                    else if (enPorVerificar)
                      const Pastilla('⏳ Por verificar', fondo: Color(0xFFE6F7F5), letra: _teal)
                    else if (enHistorial && recPor.isNotEmpty)
                      const Pastilla('⏳ Por verificar', fondo: Color(0xFFFFF4E2), letra: _ambar),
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

/// Un cierre para revisarlo: cada caja con sus montos por grupo y sus soportes; marcar lo correcto, rechazar un
/// soporte borroso, recibirlo (o recibirlo con faltante) o devolverlo; y si ya está recibido y el rol puede verificar,
/// verificarlo y procesarlo en Flujo de Caja.
class CierrePantalla extends StatefulWidget {
  const CierrePantalla({super.key, required this.api, required this.id, this.conv = 0});

  final Api api;
  final int id;
  final int conv;

  @override
  State<CierrePantalla> createState() => _CierrePantallaState();
}

class _CierrePantallaState extends State<CierrePantalla> {
  Map<String, dynamic>? _c;
  Map<String, dynamic> _permisos = const {};
  String? _error;
  String? _ultimoMsg;

  /// `registroId|clave` de cada monto marcado correcto y de cada soporte rechazado, como los quiere el servidor.
  final _ok = <String>{};
  final _rechazados = <String>{};
  final _obs = TextEditingController();
  final _obsVerif = TextEditingController();
  bool _enviando = false;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _obs.dispose();
    _obsVerif.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    try {
      final r = exigirExito(await widget.api.get('/caja-tienda/chat/cierres/${widget.id}'));
      if (!mounted) return;
      setState(() {
        _permisos = aMapa(r['permisos']);
        _c = aMapa(r['cierre']);
        _error = null;
      });
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.sinRed ? 'Sin conexión: revisa la red y vuelve a intentarlo.' : e.mensaje);
    }
  }

  List<Map<String, dynamic>> get _cajas => aListaDeMapas(_c?['cajas']);
  int get _totalCampos => _cajas.fold<int>(0, (a, c) => a + aListaDeMapas(c['campos']).length);

  bool get _puedeVerificarPerm => aBool(_permisos['verificar']);

  bool get _puedeRecibir => _c?['puede_recibir_ahora'] != null ? _c!['puede_recibir_ahora'] == true : _c?['por_recibir'] == true;
  bool get _puedeVerificar => _c?['puede_verificar_ahora'] == true;
  bool get _diaFirmado => _c?['dia_firmado'] == true;

  /// Lo que le falta al cierre (0 si cuadra o sobra), 10 nov 2026 (`Revision::faltante`): por recibir, se ofrece «Recibir con
  /// faltante»; recibido, se enseña en rojo porque lo asume la tienda.
  double get _faltante => aNum(_c?['faltante']);
  String get _faltanteTexto => '\$ ${formatoMonto(_faltante)}';

  Future<void> _verSoportes(Map<String, dynamic> caja, List<String> claves, {Map<String, dynamic>? campo}) async {
    final soportes = aListaDeMapas(caja['soportes']).where((s) => claves.contains(aTexto(s['clave']))).toList();
    if (soportes.isEmpty) return;
    final registro = aInt(caja['id']);
    final marcar = await Navigator.of(context).push<bool>(MaterialPageRoute<bool>(
      builder: (_) => _VisorSoportes(
        soportes: soportes,
        registro: registro,
        rechazados: _rechazados,
        campo: campo,
        editable: _puedeRecibir,
        alCambiar: () => setState(() {}),
      ),
    ));
    if (marcar == true && campo != null) setState(() => _ok.add('$registro|${aTexto(campo['clave'])}'));
  }

  /// Recibir (todo marcado y nada rechazado), recibir con faltante (`conFaltante`: aunque quede algo sin marcar; lo asume la
  /// tienda) o devolver.
  Future<void> _terminar({bool conFaltante = false}) async {
    final sinMarcar = _totalCampos - _ok.length;
    final recibir = conFaltante || (sinMarcar <= 0 && _rechazados.isEmpty);
    if (conFaltante) {
      final si = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: const Text('¿Recibir con faltante?'),
          content: Text('Falta $_faltanteTexto. Se recibe así y el faltante lo asume la tienda.'
              '${sinMarcar > 0 ? '\n\n$sinMarcar ${sinMarcar == 1 ? 'monto queda' : 'montos quedan'} sin marcar.' : ''}'),
          actions: [
            TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.of(d).pop(true), style: FilledButton.styleFrom(backgroundColor: _rojo), child: const Text('Recibir con faltante')),
          ],
        ),
      );
      if (si != true) return;
    } else if (recibir) {
      final si = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          title: const Text('¿Marcar como recibido?'),
          content: Text('Todos los montos están revisados y ningún soporte rechazado.'
              '${_faltante > 0 ? '\n\nTiene un faltante de $_faltanteTexto: lo asume la tienda.' : ''}'),
          actions: [
            TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.of(d).pop(true), style: FilledButton.styleFrom(backgroundColor: _verde), child: const Text('Marcar recibido')),
          ],
        ),
      );
      if (si != true) return;
    } else if (_obs.text.trim().runes.length < obsDevolverMin) {
      final escrita = await _hojaDevolver();
      if (escrita == null) return;
    }
    if (!mounted) return;
    setState(() => _enviando = true);
    try {
      final r = exigirExito(await widget.api.postJson('/caja-tienda/chat/cierres/${widget.id}', {
        'accion': conFaltante ? 'recibir_faltante' : (recibir ? 'recibir' : 'devolver'),
        'ok': _ok.toList(),
        'rechazados': _rechazados.toList(),
        'observacion': _obs.text.trim(),
        'conv': widget.conv,
      }));
      if (!mounted) return;
      final msg = aTexto(r['msg']).isEmpty ? 'Listo.' : aTexto(r['msg']);
      if (recibir && _puedeVerificarPerm) {
        _ultimoMsg = msg;
        setState(() => _enviando = false);
        avisoCorto(context, msg);
        await _cargar();
      } else {
        Navigator.of(context).pop(msg);
      }
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _enviando = false);
      avisoCorto(context, e.sinRed ? 'Sin conexión: no se guardó.' : e.mensaje, mal: true);
    }
  }

  /// Verifica y procesa el cierre en el Flujo de Caja (`POST /caja-tienda/chat/cierres/{id}/verificar`).
  Future<void> _verificar() async {
    final si = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('¿Verificar y procesar cierre #${widget.id}?'),
        content: Text(
          'El cierre quedará verificado y procesado en el Flujo de Caja.'
          '${_diaFirmado ? '\n\n⚠️ El día ya figura firmado en Flujo de Caja.' : ''}',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () => Navigator.of(d).pop(true),
            style: FilledButton.styleFrom(backgroundColor: _teal),
            child: const Text('Verificar y procesar'),
          ),
        ],
      ),
    );
    if (si != true || !mounted) return;
    setState(() => _enviando = true);
    try {
      final r = exigirExito(await widget.api.postJson('/caja-tienda/chat/cierres/${widget.id}/verificar', {
        'observacion': _obsVerif.text.trim(),
      }));
      if (!mounted) return;
      final msg = aTexto(r['msg']).isNotEmpty
          ? aTexto(r['msg'])
          : (r['ya_verificado'] == true ? 'Este cierre ya estaba verificado.' : 'Cierre verificado y procesado en el flujo de caja.');
      _ultimoMsg = msg;
      _obsVerif.clear();
      setState(() => _enviando = false);
      avisoCorto(context, msg);
      await _cargar();
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _enviando = false);
      avisoCorto(context, e.sinRed ? 'Sin conexión: no se verificó.' : e.mensaje, mal: true);
    }
  }

  /// La observación de la devolución: la misma caja de texto de la pantalla, para no perder lo escrito.
  Future<String?> _hojaDevolver() {
    final t = _obs;
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: pal.tarjeta,
      builder: (h) => StatefulBuilder(
        builder: (h, set) {
          final faltan = obsDevolverMin - t.text.trim().runes.length;
          return Padding(
            padding: EdgeInsets.fromLTRB(18, 0, 18, 18 + MediaQuery.viewInsetsOf(h).bottom),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Devolver para corrección', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: pal.tinta)),
                const SizedBox(height: 10),
                TextField(
                  controller: t,
                  autofocus: true,
                  minLines: 3,
                  maxLines: 6,
                  inputFormatters: [LengthLimitingTextInputFormatter(1000)],
                  onChanged: (_) => set(() {}),
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    labelText: 'Observación para la tienda (obligatoria, mínimo $obsDevolverMin caracteres)',
                    filled: true,
                    fillColor: pal.superficie,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(faltan > 0 ? 'Faltan $faltan caracteres' : 'Lista para devolver', style: TextStyle(fontSize: 12.5, color: pal.oscuro(faltan > 0 ? _ambar : _verde))),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: faltan > 0 ? null : () => Navigator.of(h).pop(t.text.trim()),
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 50), backgroundColor: _rojo),
                  child: const Text('↩ Devolver para corrección', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_ultimoMsg);
      },
      child: Scaffold(
        backgroundColor: pal.pantalla(pal.superficie),
        appBar: AppBar(
          backgroundColor: pal.fondo,
          surfaceTintColor: Colors.white,
          foregroundColor: pal.tinta,
          titleSpacing: 0,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Cierre #${widget.id}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              if (c != null)
                Text('${aTexto(c['cajero'])} · ${aTexto(c['dia'])} ${aTexto(c['fecha'])}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: pal.gris)),
            ],
          ),
        ),
        body: c == null ? CargandoFicha(error: _error, alReintentar: _error == null ? null : _cargar) : _cuerpo(c),
        bottomNavigationBar: c == null ? null : (_puedeRecibir ? _pie() : (_puedeVerificar ? _pieVerificar() : null)),
      ),
    );
  }

  Widget _cuerpo(Map<String, dynamic> c) {
    final dev = c['devolucion'] is Map ? aMapa(c['devolucion']) : null;
    final rec = c['recibido'] is Map ? aMapa(c['recibido']) : null;
    final ver = c['verificado'] is Map ? aMapa(c['verificado']) : null;
    final pasos = aListaDeMapas(c['pasos']);
    final historial = aListaDeMapas(c['historial']);
    final estadoClave = aTexto(c['estado_clave']);
    final estadoLabel = aTexto(c['estado_label']);
    final revisadoOk = (aMapa(c['revision'])['ok'] is List ? aMapa(c['revision'])['ok'] as List : const []).map(aTexto).toSet();

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16), border: Border.all(color: pal.borde)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: Text(aTexto(c['tiendas']), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.tinta))),
                  if (estadoLabel.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    ChipEstadoCierre(clave: estadoClave.isEmpty ? aTexto(c['estado']) : estadoClave, etiqueta: estadoLabel),
                  ],
                ],
              ),
              if (pasos.isNotEmpty) PasosCierreCaja(pasos: pasos),
              const SizedBox(height: 6),
              Text('Total \$ ${aTexto(c['total'])}', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
              Text(
                '${aTexto(c['operaciones']).isEmpty ? '' : 'Operaciones \$ ${aTexto(c['operaciones'])} · '}Diferencia ${aTexto(c['diferencia'])}',
                style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: colorDiferencia(aTexto(c['color']))),
              ),
              if (_puedeRecibir) ...[
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: _totalCampos == 0 ? 0 : (_ok.length / _totalCampos).clamp(0.0, 1.0),
                    minHeight: 6,
                    color: _verde,
                    backgroundColor: pal.claro(const Color(0xFFEEF1F5)),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Revisado ${_ok.length} de $_totalCampos${_rechazados.isEmpty ? '' : ' · ${_rechazados.length} soporte${_rechazados.length == 1 ? '' : 's'} rechazado${_rechazados.length == 1 ? '' : 's'}'}',
                  style: TextStyle(fontSize: 12.5, color: pal.gris),
                ),
              ],
            ],
          ),
        ),
        if (dev != null && dev['activa'] == true && c['corregido'] != true)
          _Aviso('Devuelto por ${aTexto(dev['por'])} · ${aTexto(dev['en'])} — Esperando a que la tienda lo corrija.${aTexto(dev['observacion']).isEmpty ? '' : '\n«${aTexto(dev['observacion'])}»'}', _ambar),
        if (c['corregido'] == true) const _Aviso('Corregido por la tienda. Lo marcado en ámbar es lo que se devolvió: míralo primero.', _ambar),
        if (rec != null) _Aviso('✓ Recibido por ${aTexto(rec['por'])} · ${aTexto(rec['en'])}${aTexto(rec['observacion']).isEmpty ? '' : '\n«${aTexto(rec['observacion'])}»'}', _verde),
        if (rec != null && _faltante > 0) _Aviso('⚠️ Recibido con faltante de $_faltanteTexto · Lo asume la tienda', _rojo),
        if (ver != null)
          _Aviso(
            '✓ Verificado y procesado en Flujo de Caja por ${aTexto(ver['por'])}${aTexto(ver['en']).isEmpty ? '' : ' · ${aTexto(ver['en'])}'}${aTexto(ver['observacion']).isEmpty ? '' : '\n«${aTexto(ver['observacion'])}»'}',
            _teal,
          ),
        if (rec != null && ver == null && _diaFirmado)
          const _Aviso('🔒 El día ya está firmado en Flujo de Caja. Verifica con precaución o consulta administración.', _ambar),
        if (!_puedeRecibir && !_puedeVerificar && rec != null && ver == null && !_puedeVerificarPerm)
          _Aviso('Solo lectura: cierre recibido, pendiente de verificación en Flujo de Caja.', pal.gris),
        for (final caja in _cajas) _caja(caja, revisadoOk),
        if (historial.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 12),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16), border: Border.all(color: pal.borde)),
            child: HistorialCierreCaja(historial: historial),
          ),
        if (_puedeRecibir) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _obs,
            minLines: 2,
            maxLines: 5,
            inputFormatters: [LengthLimitingTextInputFormatter(1000)],
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Observación (obligatoria si lo devuelves)',
              filled: true,
              fillColor: pal.tarjeta,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ] else if (_puedeVerificar) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _obsVerif,
            minLines: 2,
            maxLines: 4,
            inputFormatters: [LengthLimitingTextInputFormatter(1000)],
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: 'Observación de verificación (opcional)',
              filled: true,
              fillColor: pal.tarjeta,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ],
      ],
    );
  }

  Widget _caja(Map<String, dynamic> caja, Set<String> revisadoOk) {
    final registro = aInt(caja['id']);
    final campos = aListaDeMapas(caja['campos']);
    final antes = aMapa(caja['antes']);
    final devueltos = (antes['campos'] is List ? antes['campos'] as List : const []).map(aTexto).toSet();
    final grupos = <String, List<Map<String, dynamic>>>{};
    for (final f in campos) {
      grupos.putIfAbsent(aTexto(f['grupo']), () => []).add(f);
    }
    return Container(
      margin: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16), border: Border.all(color: pal.borde)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: pal.claro(const Color(0xFFF8FAFC)),
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text('${aTexto(caja['tienda'])}${aTexto(caja['numero']).isEmpty ? '' : ' · Caja ${aTexto(caja['numero'])}'}',
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: pal.tinta)),
                ),
                Text('\$ ${aTexto(caja['total'])}', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
              ],
            ),
          ),
          if (aTexto(caja['observacion']).isNotEmpty)
            Padding(padding: const EdgeInsets.fromLTRB(14, 8, 14, 0), child: Text('Nota del cajero: ${aTexto(caja['observacion'])}', style: TextStyle(fontSize: 13, color: pal.tinta2))),
          for (final g in grupos.entries) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
              child: Text((_titulosGrupo[g.key] ?? g.key).toUpperCase(), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: pal.gris, letterSpacing: 0.5)),
            ),
            for (final f in g.value) _campo(caja, registro, f, devueltos.contains(aTexto(f['clave'])), revisadoOk),
          ],
          const SizedBox(height: 6),
        ],
      ),
    );
  }

  Widget _campo(Map<String, dynamic> caja, int registro, Map<String, dynamic> f, bool sedevolvio, Set<String> revisadoOk) {
    final clave = '$registro|${aTexto(f['clave'])}';
    final marcado = _puedeRecibir ? _ok.contains(clave) : revisadoOk.contains(clave);
    final soportes = (f['soportes'] is List ? f['soportes'] as List : const []).map(aTexto).toList();
    final rechazadosAqui = soportes.where((s) => _rechazados.contains('$registro|$s')).length;
    return Container(
      color: sedevolvio ? pal.claro(const Color(0xFFFFF7E6)) : null,
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(aTexto(f['etiqueta']), style: TextStyle(fontSize: 13.5, color: pal.tinta2)),
                Text(aTexto(f['valor']), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta, fontFeatures: const [FontFeature.tabularFigures()])),
                if (sedevolvio) Text('Se devolvió: revísalo', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.oscuro(_ambar))),
                if (soportes.isNotEmpty)
                  TextButton.icon(
                    style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
                    onPressed: () => _verSoportes(caja, soportes, campo: f),
                    icon: const Icon(Icons.attach_file_rounded, size: 17),
                    label: Text(rechazadosAqui > 0 ? 'Ver el soporte · $rechazadosAqui rechazado' : (soportes.length == 1 ? 'Ver el soporte' : 'Ver los ${soportes.length} soportes')),
                  ),
              ],
            ),
          ),
          if (_puedeRecibir)
            IconButton(
              tooltip: marcado ? 'Quitar la marca' : 'Monto correcto',
              onPressed: () => setState(() => marcado ? _ok.remove(clave) : _ok.add(clave)),
              icon: Icon(marcado ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, color: pal.oscuro(marcado ? _verde : grisClaro), size: 30),
            )
          else if (marcado)
            Padding(padding: const EdgeInsets.all(10), child: Icon(Icons.check_circle_rounded, color: pal.oscuro(_verde))),
        ],
      ),
    );
  }

  Widget _pie() {
    final sinMarcar = _totalCampos - _ok.length;
    final recibir = sinMarcar <= 0 && _rechazados.isEmpty;
    // Con faltante, algo sin marcar y ningún soporte rechazado se puede recibir igual (lo asume la tienda). Un soporte
    // rechazado es para devolver: el servidor lo rechaza.
    final conFaltante = !recibir && _faltante > 0 && _rechazados.isEmpty;
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
        decoration: BoxDecoration(color: pal.tarjeta, border: Border(top: BorderSide(color: pal.borde))),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                recibir
                    ? 'Todo revisado y correcto'
                    : '${sinMarcar > 0 ? '$sinMarcar sin marcar' : 'Todo marcado'}${_rechazados.isEmpty ? '' : ' · ${_rechazados.length} soporte${_rechazados.length == 1 ? '' : 's'} rechazado${_rechazados.length == 1 ? '' : 's'}'}',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.oscuro(recibir ? _verde : _ambar)),
              ),
            ),
            if (conFaltante) ...[
              OutlinedButton(
                key: const ValueKey('cierre_recibir_faltante'),
                onPressed: _enviando ? null : () => _terminar(conFaltante: true),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  foregroundColor: pal.oscuro(_rojo),
                  side: BorderSide(color: pal.oscuro(_rojo), width: 1.5),
                ),
                child: Text('⚠ Recibir con faltante de $_faltanteTexto', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              ),
              const SizedBox(height: 8),
            ],
            FilledButton(
              onPressed: _enviando ? null : _terminar,
              style: FilledButton.styleFrom(minimumSize: const Size(0, 50), backgroundColor: recibir ? _verde : _rojo),
              child: Text(_enviando ? 'Guardando…' : (recibir ? '✓ Marcar recibido' : '↩ Devolver para corrección'), style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pieVerificar() {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        decoration: BoxDecoration(color: pal.tarjeta, border: Border(top: BorderSide(color: pal.borde))),
        child: FilledButton(
          key: const ValueKey('cierre_verificar_btn'),
          onPressed: _enviando ? null : _verificar,
          style: FilledButton.styleFrom(minimumSize: const Size(0, 50), backgroundColor: _teal),
          child: Text(
            _enviando ? 'Verificando…' : '✓ Verificar y procesar (Flujo de caja)',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
        ),
      ),
    );
  }
}

/// Los soportes de un monto, uno tras otro: la foto (tocar amplía) o el PDF; rechazar el que se ve borroso y, al
/// final, «✓ Monto correcto».
class _VisorSoportes extends StatefulWidget {
  const _VisorSoportes({required this.soportes, required this.registro, required this.rechazados, required this.campo, required this.editable, required this.alCambiar});

  final List<Map<String, dynamic>> soportes;
  final int registro;
  final Set<String> rechazados;
  final Map<String, dynamic>? campo;
  final bool editable;
  final VoidCallback alCambiar;

  @override
  State<_VisorSoportes> createState() => _VisorSoportesState();
}

class _VisorSoportesState extends State<_VisorSoportes> {
  int _i = 0;

  @override
  Widget build(BuildContext context) {
    final s = widget.soportes[_i];
    final clave = '${widget.registro}|${aTexto(s['clave'])}';
    final rechazado = widget.rechazados.contains(clave);
    final ultimo = _i == widget.soportes.length - 1;
    final url = urlDelSitio(aTexto(s['url']));
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(aTexto(s['etiqueta']), style: const TextStyle(fontSize: 16)),
            Text('Soporte ${_i + 1} de ${widget.soportes.length}${widget.campo == null ? '' : ' · Monto en el cierre ${aTexto(widget.campo!['valor'])}'}',
                style: const TextStyle(fontSize: 12, color: Colors.white70)),
          ],
        ),
      ),
      body: s['pdf'] == true
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.picture_as_pdf_rounded, size: 64, color: Colors.white70),
                  const SizedBox(height: 8),
                  const Text('📄 Es un PDF.', style: TextStyle(color: Colors.white)),
                  TextButton(onPressed: () => abrirEnlace(context, url), child: const Text('Abrir el PDF')),
                ],
              ),
            )
          : InteractiveViewer(
              maxScale: 5,
              child: Center(
                child: Image.network(
                  url,
                  fit: BoxFit.contain,
                  loadingBuilder: (_, child, p) => p == null ? child : const CircularProgressIndicator(color: Colors.white),
                  errorBuilder: (_, __, ___) => Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('No se pudo cargar el soporte.', style: TextStyle(color: Colors.white)),
                      TextButton(onPressed: () => abrirEnlace(context, url), child: const Text('Abrirlo en el navegador')),
                    ],
                  ),
                ),
              ),
            ),
      bottomNavigationBar: !widget.editable
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          setState(() => rechazado ? widget.rechazados.remove(clave) : widget.rechazados.add(clave));
                          widget.alCambiar();
                        },
                        style: OutlinedButton.styleFrom(foregroundColor: pal.oscuro(rechazado ? Colors.white : const Color(0xFFFCA5A5)), side: BorderSide(color: pal.claro(const Color(0xFFFCA5A5))), backgroundColor: rechazado ? _rojo : null, minimumSize: const Size(0, 48)),
                        child: Text(rechazado ? '✕ Rechazado' : 'Rechazar: está borroso'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton(
                        onPressed: () {
                          if (!ultimo) {
                            setState(() => _i++);
                          } else {
                            Navigator.of(context).pop(widget.campo != null && !widget.soportes.any((x) => widget.rechazados.contains('${widget.registro}|${aTexto(x['clave'])}')));
                          }
                        },
                        style: FilledButton.styleFrom(backgroundColor: _verde, minimumSize: const Size(0, 48)),
                        child: Text(!ultimo ? 'Siguiente ›' : (widget.campo != null ? '✓ Monto correcto' : 'Se ve bien')),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

class _Aviso extends StatelessWidget {
  const _Aviso(this.texto, this.color);

  final String texto;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
      child: Text(texto, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.oscuro(color), height: 1.35)),
    );
  }
}

class _Vacio extends StatelessWidget {
  const _Vacio({required this.icono, required this.titulo, required this.texto});

  final String icono;
  final String titulo;
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 60, 20, 20),
      child: Column(
        children: [
          Text(icono, style: const TextStyle(fontSize: 40)),
          const SizedBox(height: 8),
          Text(titulo, textAlign: TextAlign.center, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: pal.tinta)),
          const SizedBox(height: 4),
          Text(texto, textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: pal.gris, height: 1.4)),
        ],
      ),
    );
  }
}
