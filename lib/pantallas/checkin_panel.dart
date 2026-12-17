import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api.dart';
import '../estado/checkin_panel_estado.dart';
import '../modelos/fichas.dart' show urlDelSitio;
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/checkin_piezas.dart' show BotonObservacionCheckin;
import '../ui/ficha_comun.dart';
import 'averias_panel.dart' show abrirAveria;
import 'control_diario.dart';
import 'visor_imagenes.dart';

// «Check-in de vehículos» de Mi panel (app 0.9.15, 31 oct 2026), como la página del chat web
// (`chat/checkin_diario_panel.blade.php`): «Check-ins» por período y carro, con lo que falta hoy y el detalle con sus
// fotos, y «Plantilla», donde quien tiene «Editar check-in» cambia las preguntas. Lo hecho vale para los próximos
// check-ins: los ya hechos se quedan como estaban (el servidor apaga la pregunta quitada, no la borra).
//
// Desde la 0.9.31 (9 nov 2026) es el «Control diario de vehículo», como Asistencias: con un servidor que lo tiene, abre en
// «El día» y suma «Avisos» y «Ranking» (`control_diario.dart`) a las dos de antes.
//
// Desde la 0.9.43 (18 nov 2026) Mi panel abre la bitácora del día (`bitacora_vehiculos.dart`) con un servidor que la
// tiene; estas pestañas siguen tal cual con el de antes. La bitácora abre aquí, cada una SOLA y sin la barra de pestañas
// ([CheckinPanelPantalla.sola]), sus pantallas de «Más» y la de los avisos.

Color get _suelo => pal.pantalla(pal.superficie);
Color get _papel => pal.tarjeta;
Color get _tinta => pal.tinta;
Color get _gris => pal.oscuro(const Color(0xFF475569));
Color get _suave => pal.oscuro(const Color(0xFF334155));
Color get _linea => pal.claro(const Color(0xFFE2E8F0));
Color get _acento => pal.oscuro(const Color(0xFF1D4ED8));
Color get _acentoVelo => pal.claro(const Color(0xFFDBEAFE));
Color get _rojo => pal.oscuro(const Color(0xFFB91C1C));
Color get _rojoVelo => pal.claro(const Color(0xFFFEE2E2));
Color get _verde => pal.oscuro(const Color(0xFF15803D));
Color get _verdeVelo => pal.claro(const Color(0xFFDCFCE7));
Color get _ambar => pal.oscuro(const Color(0xFFB45309));
Color get _ambarVelo => pal.claro(const Color(0xFFFEF3C7));

class CheckinPanelPantalla extends StatefulWidget {
  const CheckinPanelPantalla({super.key, required this.api, this.estado, this.inicio, this.sola});

  final Api api;

  /// Para las pruebas, y desde la 0.9.43 el de la bitácora del día, que abre aquí sus pantallas con su mismo estado.
  final CheckinPanelEstado? estado;

  /// El inicio ya leído (`mi-panel/checkin-diario/inicio`): la entrada del panel (`ControlDiarioEntrada`, 18 nov 2026) lo
  /// lee para elegir entre la bitácora y estas pestañas, y así no se pide dos veces.
  final Map<String, dynamic>? inicio;

  /// Una sola vista, sin la barra de pestañas y con su propio título: `checkins` (el historial), `plantilla`, `ranking` o
  /// `avisos`. Así las abre la bitácora del día (18 nov 2026).
  final String? sola;

  @override
  State<CheckinPanelPantalla> createState() => _CheckinPanelPantallaState();
}

class _CheckinPanelPantallaState extends State<CheckinPanelPantalla> {
  late final CheckinPanelEstado _e = widget.estado ?? CheckinPanelEstado(widget.api);

  /// La pestaña: `dia`, `avisos`, `ranking`, `checkins` o `plantilla`. Sin elegir, «El día» si el servidor tiene el
  /// control diario, y si no, «Check-ins».
  late String? _tab = widget.sola;
  String get _vista => _tab ?? (_e.control.hay ? 'dia' : 'checkins');
  bool get _plantilla => _vista == 'plantilla';

  /// El título y lo de debajo de cada vista sola, los de la web (`VISTAS` de `checkin_diario_panel.blade.php`).
  static const _solas = {
    'checkins': ('Historial de chequeos', 'Cualquier día, con sus fotos'),
    'plantilla': ('Plantilla del chequeo', 'Las preguntas de cada chequeo'),
    'ranking': ('Ranking', 'Por carro y por quien hace el chequeo'),
    'avisos': ('Avisos', 'De que no se pudo hacer el chequeo'),
  };

  @override
  void initState() {
    super.initState();
    _e.addListener(_alCambiar);
    _e.control.addListener(_alCambiar);
    if (widget.estado == null) _e.abrir(inicio: widget.inicio);
    // Una vista sola carga lo suyo cada vez que se abre, como la web. «Avisos» abre siempre en los que esperan: el botón de
    // la bitácora dice «N avisos por aprobar», y «Resueltos» de la visita anterior se quedaba puesto.
    final c = _e.control;
    switch (widget.sola) {
      case 'avisos':
        c.cargarAvisos(resueltos: false);
      case 'ranking':
        c.cargarRanking();
      case 'checkins':
        if (widget.estado != null && _e.desde.isEmpty && !_e.cargandoLista) _e.cargar();
    }
  }

  @override
  void dispose() {
    _e.control.removeListener(_alCambiar);
    _e.removeListener(_alCambiar);
    // El estado de la bitácora sigue vivo al volver de una vista sola: lo cierra la bitácora.
    if (widget.sola == null || widget.estado == null) _e.cerrar();
    super.dispose();
  }

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  void _aviso(String t, {bool mal = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(t), behavior: SnackBarBehavior.floating, backgroundColor: mal ? const Color(0xFF991B1B) : null));
  }

  Future<bool> _confirmar(String texto, {String si = 'Sí', String no = 'Cancelar'}) async =>
      await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(
          content: Text(texto),
          actions: [
            TextButton(onPressed: () => Navigator.of(d).pop(false), child: Text(no)),
            FilledButton(onPressed: () => Navigator.of(d).pop(true), child: Text(si)),
          ],
        ),
      ) ??
      false;

  Future<void> _salir() async {
    if (_e.sucia && !await _confirmar('La plantilla tiene cambios sin guardar. ¿Salir sin guardarlos?', si: 'Salir')) return;
    // En una vista sola el estado es el de la bitácora, que sigue vivo: lo no guardado se descarta, como en la web.
    if (widget.sola != null && _e.sucia) _e.descartar();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_e.sucia,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _salir();
      },
      child: Scaffold(
        backgroundColor: _suelo,
        body: SafeArea(
          child: Column(
            children: [
              _cabecera(),
              if (!_e.cargando && _e.error == null && widget.sola == null) _pestanas(),
              Expanded(
                child: _e.cargando
                    ? const CargandoFicha()
                    : _e.error != null
                        ? CargandoFicha(error: _e.error, alReintentar: _e.abrir)
                        : switch (_vista) {
                            'plantilla' => _vistaPlantilla(),
                            'dia' => VistaDiaControl(e: _e.control, alVerCheckin: _verDetalle, alAvisar: _avisarDesdeElDia),
                            'avisos' => VistaAvisosControl(e: _e.control, alAprobar: _aprobar, alRechazar: _rechazar),
                            'ranking' => VistaRankingControl(e: _e.control, alElegirFechas: _elegirFechas),
                            _ => _vistaCheckins(),
                          },
              ),
              if (_plantilla && _e.sucia) _barraGuardar(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cabecera() => Container(
        color: _papel,
        padding: const EdgeInsets.fromLTRB(4, 4, 14, 8),
        child: Row(
          children: [
            IconButton(tooltip: 'Volver', onPressed: _salir, icon: Icon(Icons.arrow_back_rounded, color: _tinta)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_solas[widget.sola]?.$1 ?? (_e.control.hay ? 'Control diario de vehículo' : 'Check-in de vehículos'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _tinta)),
                  Text(_solas[widget.sola]?.$2 ?? (_e.control.hay ? 'Cada carro, de lunes a sábado' : 'El de todos los días, carro por carro'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: _gris)),
                ],
              ),
            ),
            const SizedBox(width: 6),
            BotonObservacionCheckin(api: _e.api),
          ],
        ),
      );

  /// Cambiar de pestaña; las del control diario se cargan la primera vez que se abren.
  void _irA(String tab) {
    setState(() => _tab = tab);
    final c = _e.control;
    if (tab == 'dia' && c.dia == null && !c.cargandoDia) c.cargarDia();
    if (tab == 'avisos' && !c.cargandoAvisos) c.cargarAvisos();
    if (tab == 'ranking' && c.ranking == null && !c.cargandoRanking) c.cargarRanking();
  }

  Widget _pestanas() {
    if (!_e.control.hay) {
      return Container(
        color: _papel,
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
        child: Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(color: _suelo, borderRadius: BorderRadius.circular(12)),
          child: Row(
            children: [
              Expanded(child: _pestana('Check-ins', !_plantilla, () => _irA('checkins'), const ValueKey('cp_tab_checkins'))),
              Expanded(child: _pestana('Plantilla · ${_e.plantilla.length}', _plantilla, () => _irA('plantilla'), const ValueKey('cp_tab_plantilla'))),
            ],
          ),
        ),
      );
    }
    // Cinco no caben en 360 px: van en una fila que se desliza, como las de la web en el teléfono.
    final avisos = _e.control.porAprobar;
    final tabs = [
      ('dia', 'El día'),
      ('avisos', avisos > 0 ? 'Avisos · $avisos' : 'Avisos'),
      ('ranking', 'Ranking'),
      ('checkins', 'Check-ins'),
      ('plantilla', 'Plantilla · ${_e.plantilla.length}'),
    ];
    return Container(
      color: _papel,
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: _suelo, borderRadius: BorderRadius.circular(12)),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final (clave, texto) in tabs)
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 84),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 1),
                    child: _pestana(texto, _vista == clave, () => _irA(clave), ValueKey('cp_tab_$clave'), ancho: true),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// «⚠ Poner aviso» desde «El día», con la fecha de ese día.
  Future<void> _avisarDesdeElDia(Map<String, dynamic> v, String fecha) async {
    final c = _e.control;
    final msg = await abrirAvisoNoSePudo(context, api: widget.api, fecha: fecha, motivos: c.motivos, fijo: v, esHoy: fecha == c.hoy || c.esHoy);
    if (msg == null || !mounted) return;
    _aviso(msg);
    await c.cargarDia();
  }

  Future<void> _aprobar(Map<String, dynamic> a) async {
    final error = await _e.control.resolver(aInt(a['id']), aprobar: true);
    if (!mounted) return;
    _aviso(error ?? 'Aviso aprobado: ese día queda justificado.', mal: error != null);
  }

  /// Rechazar pide la nota: es lo que lee quien puso el aviso.
  Future<void> _rechazar(Map<String, dynamic> a) async {
    final nota = await showDialog<String>(context: context, builder: (_) => const _NotaRechazo());
    if (nota == null || !mounted) return;
    final error = await _e.control.resolver(aInt(a['id']), aprobar: false, nota: nota);
    if (!mounted) return;
    _aviso(error ?? 'Aviso rechazado: ese día cuenta como no hecho.', mal: error != null);
  }

  /// «Elegir» del ranking: desde y hasta con el calendario, sin pasar de hoy ni antes del control.
  Future<void> _elegirFechas() async {
    final c = _e.control;
    final hoy = DateTime.tryParse(c.hoy) ?? DateTime.now();
    final desde = DateTime.tryParse(c.desde) ?? DateTime(hoy.year, 1, 1);
    final r = await showDateRangePicker(
      context: context,
      firstDate: desde.isAfter(hoy) ? hoy : desde,
      lastDate: hoy,
      initialDateRange: DateTimeRange(start: hoy.subtract(Duration(days: hoy.day - 1)).isBefore(desde) ? desde : hoy.subtract(Duration(days: hoy.day - 1)), end: hoy),
    );
    if (r == null || !mounted) return;
    String iso(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    await c.cargarRanking(clave: 'elegir', desde: iso(r.start), hasta: iso(r.end));
  }

  Widget _pestana(String t, bool on, VoidCallback alTocar, Key key, {bool ancho = false}) => GestureDetector(
        key: key,
        onTap: alTocar,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
          height: 38,
          padding: ancho ? const EdgeInsets.symmetric(horizontal: 12) : null,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? _papel : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            boxShadow: on ? const [BoxShadow(color: Color(0x14000000), blurRadius: 3, offset: Offset(0, 1))] : null,
          ),
          child: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: on ? FontWeight.w800 : FontWeight.w600, color: on ? _tinta : _gris)),
        ),
      );

  // ── Check-ins ──────────────────────────────────────────────

  Widget _vistaCheckins() {
    final hijos = <Widget>[
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final (clave, nombre) in CheckinPanelEstado.periodos)
            ChoiceChip(
              key: ValueKey('cp_per_$clave'),
              label: Text(nombre),
              selected: _e.periodo == clave,
              onSelected: (_) => _e.elegirPeriodo(clave),
              showCheckmark: false,
              labelStyle: TextStyle(fontWeight: FontWeight.w700, color: _e.periodo == clave ? Colors.white : _tinta),
              selectedColor: _acento,
              backgroundColor: _papel,
              side: BorderSide(color: _e.periodo == clave ? _acento : _linea),
            ),
        ],
      ),
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(color: _papel, borderRadius: BorderRadius.circular(12), border: Border.all(color: _linea)),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<int>(
            key: const ValueKey('cp_vehiculo'),
            isExpanded: true,
            value: _e.vehiculos.any((v) => aInt(v['id']) == _e.vehiculo) ? _e.vehiculo : 0,
            items: [
              const DropdownMenuItem(value: 0, child: Text('Todos los vehículos')),
              for (final v in _e.vehiculos)
                DropdownMenuItem(
                  value: aInt(v['id']),
                  child: Text('${aTexto(v['nombre'])}${aTexto(v['placa']).isEmpty ? '' : ' · ${aTexto(v['placa'])}'}', maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) => _e.elegirVehiculo(v ?? 0),
          ),
        ),
      ),
      const SizedBox(height: 14),
    ];
    if (_e.cargandoLista && _e.filas.isEmpty) {
      hijos.add(const Padding(padding: EdgeInsets.only(top: 30), child: Center(child: CircularProgressIndicator())));
    } else if (_e.errorLista != null) {
      hijos.add(GestureDetector(
        onTap: _e.cargar,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: _rojoVelo, borderRadius: BorderRadius.circular(14)),
          child: Text(_e.errorLista!, style: TextStyle(color: _rojo, fontWeight: FontWeight.w700)),
        ),
      ));
    } else {
      if (_e.incluyeHoy) hijos.add(_faltan());
      if (_e.filas.isEmpty) {
        hijos.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: 30),
          child: Column(
            children: [
              Text('Sin check-ins ${_e.periodo == 'hoy' ? 'hoy' : 'en estos días'}', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _tinta)),
              const SizedBox(height: 4),
              Text('Se hacen desde el chat, con la herramienta «Check-in diario».', textAlign: TextAlign.center, style: TextStyle(fontSize: 13.5, color: _gris)),
            ],
          ),
        ));
      }
      var dia = '';
      for (final c in _e.filas) {
        final f = aTexto(c['fecha']);
        if (f != dia) {
          dia = f;
          final n = _e.nombreDia(f);
          hijos.add(Padding(
            padding: EdgeInsets.fromLTRB(2, hijos.length > 3 ? 8 : 0, 2, 8),
            child: Text(n.isEmpty ? n : n[0].toUpperCase() + n.substring(1), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _suave)),
          ));
        }
        hijos.add(_tarjeta(c));
      }
    }
    return RefreshIndicator(
      onRefresh: _e.cargar,
      child: ListView(padding: const EdgeInsets.fromLTRB(14, 14, 14, 28), children: hijos),
    );
  }

  Widget _faltan() {
    final total = _e.totalHoy, faltan = _e.faltanHoy.length, hechos = _e.hechosHoy;
    return Container(
      key: const ValueKey('cp_faltan'),
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(color: _papel, borderRadius: BorderRadius.circular(14), border: Border.all(color: _linea)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(faltan > 0 ? 'Faltan $faltan hoy' : 'Todos revisados hoy', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _tinta))),
              Text('$hechos de $total', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _tinta, fontFeatures: const [FontFeature.tabularFigures()])),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: total > 0 ? hechos / total : 0),
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOut,
                builder: (_, v, __) => LinearProgressIndicator(value: v, minHeight: 8, color: _verde, backgroundColor: _rojoVelo),
              ),
            ),
          ),
          if (faltan > 0)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final v in _e.faltanHoy)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(color: _suelo, borderRadius: BorderRadius.circular(20), border: Border.all(color: _linea)),
                    child: Text('${aTexto(v['nombre'])}${aTexto(v['placa']).isEmpty ? '' : ' · ${aTexto(v['placa'])}'}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _suave)),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _tarjeta(Map<String, dynamic> c) {
    final v = aMapa(c['vehiculo']);
    final alertas = aInt(c['alertas']);
    final fotos = aInt(c['fotos']);
    final resumen = aListaDeMapas(c['resumen']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: _papel,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          key: ValueKey('cp_checkin_${aInt(c['id'])}'),
          borderRadius: BorderRadius.circular(14),
          onTap: () => _verDetalle(aInt(c['id'])),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: alertas > 0 ? pal.claro(const Color(0xFFFDE68A)) : _linea)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(color: alertas > 0 ? _ambarVelo : _verdeVelo, borderRadius: BorderRadius.circular(12)),
                      child: Icon(alertas > 0 ? Icons.warning_amber_rounded : Icons.check_rounded, color: alertas > 0 ? _ambar : _verde, size: 22),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text.rich(
                            TextSpan(children: [
                              TextSpan(text: aTexto(v['nombre'])),
                              if (aTexto(v['placa']).isNotEmpty) TextSpan(text: '  ${aTexto(v['placa'])}', style: const TextStyle(letterSpacing: 0.6)),
                            ]),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _tinta),
                          ),
                          Text(
                            '${aTexto(c['hora'])}${aTexto(c['por']).isEmpty ? '' : ' · ${aTexto(c['por'])}'}${fotos > 0 ? ' · $fotos ${fotos == 1 ? 'foto' : 'fotos'}' : ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5, color: _gris),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(color: alertas > 0 ? _ambarVelo : _verdeVelo, borderRadius: BorderRadius.circular(20)),
                      child: Text(alertas > 0 ? '$alertas por revisar' : 'Todo bien', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: alertas > 0 ? _ambar : _verde)),
                    ),
                  ],
                ),
                if (resumen.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text.rich(
                      TextSpan(children: [
                        for (var i = 0; i < resumen.length; i++) ...[
                          if (i > 0) const TextSpan(text: ' · '),
                          TextSpan(
                            text: '${aTexto(resumen[i]['p'])}: ',
                            style: aBool(resumen[i]['mal']) ? TextStyle(color: _rojo, fontWeight: FontWeight.w800) : null,
                          ),
                          TextSpan(
                            text: aTexto(resumen[i]['r']).isEmpty ? 'foto' : aTexto(resumen[i]['r']),
                            style: TextStyle(fontWeight: FontWeight.w700, color: aBool(resumen[i]['mal']) ? _rojo : _tinta),
                          ),
                        ],
                      ]),
                      style: TextStyle(fontSize: 13, color: _suave, height: 1.45),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _verDetalle(int id) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: _papel,
      builder: (_) => FractionallySizedBox(heightFactor: 0.9, child: _Detalle(estado: _e, id: id)),
    );
  }

  // ── Plantilla ──────────────────────────────────────────────

  Widget _vistaPlantilla() {
    final L = _e.plantilla;
    final ed = _e.puedeEditar;
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 0, 2, 12),
          child: Text(
            ed
                ? 'Toca una pregunta para cambiarla. Lo que cambies vale para los próximos check-ins: los ya hechos se quedan como estaban.'
                : 'Solo quien tiene «Editar check-in» en Control de vehículos puede cambiarla.',
            style: TextStyle(fontSize: 13, color: _gris, height: 1.4),
          ),
        ),
        for (var k = 0; k < L.length; k++) _filaPregunta(k, L[k], ed),
        if (L.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Center(child: Text('Sin preguntas. Agrega la primera.', style: TextStyle(fontSize: 14, color: _gris))),
          ),
        if (ed && L.length < _e.topePreguntas)
          OutlinedButton.icon(
            key: const ValueKey('cp_agregar'),
            onPressed: () => _editar(_e.agregar(), nueva: true),
            icon: const Icon(Icons.add_rounded),
            label: const Text('Agregar pregunta'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
              foregroundColor: _tinta,
              side: BorderSide(color: pal.oscuro(const Color(0xFF94A3B8)), width: 1.5),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
            ),
          ),
      ],
    );
  }

  Widget _filaPregunta(int k, PreguntaPlantilla p, bool ed) {
    final chips = <Widget>[
      if (p.tipo == 'opciones')
        for (final o in p.opciones) _chip(o.t, o.mal ? _rojoVelo : _suelo, o.mal ? _rojo : _suave),
      if (p.conFoto || p.tipo == 'solo_foto') _chip('📷 Con foto', _acentoVelo, _acento),
      if (!p.obligatoria && p.tipo != 'solo_foto') _chip('Opcional', _suelo, _suave),
    ];
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
      decoration: BoxDecoration(color: _papel, borderRadius: BorderRadius.circular(14), border: Border.all(color: _linea)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 28,
            height: 28,
            margin: const EdgeInsets.only(top: 2),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: _tinta, shape: BoxShape.circle),
            child: Text('${k + 1}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: _papel)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: InkWell(
              key: ValueKey('cp_preg_$k'),
              onTap: ed ? () => _editar(k) : null,
              borderRadius: BorderRadius.circular(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(p.texto.isEmpty ? '(sin texto)' : p.texto, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: _tinta)),
                  Text(_e.nombreTipo(p.tipo), style: TextStyle(fontSize: 12.5, color: _gris)),
                  if (chips.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Wrap(spacing: 4, runSpacing: 4, children: chips)),
                ],
              ),
            ),
          ),
          if (ed)
            Column(
              children: [
                _flecha(Icons.keyboard_arrow_up_rounded, 'Subir', k > 0 ? () => _e.mover(k, -1) : null),
                const SizedBox(height: 4),
                _flecha(Icons.keyboard_arrow_down_rounded, 'Bajar', k < _e.plantilla.length - 1 ? () => _e.mover(k, 1) : null),
              ],
            ),
        ],
      ),
    );
  }

  Widget _chip(String t, Color fondo, Color letra) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(20)),
        child: Text(t, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: letra)),
      );

  Widget _flecha(IconData i, String nombre, VoidCallback? alTocar) => SizedBox(
        width: 36,
        height: 32,
        child: IconButton.filledTonal(
          tooltip: nombre,
          padding: EdgeInsets.zero,
          onPressed: alTocar,
          icon: Icon(i, size: 20),
        ),
      );

  Future<void> _editar(int k, {bool nueva = false}) async {
    final copia = _e.plantilla[k].copia();
    final r = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: _papel,
      builder: (_) => _EditorPregunta(estado: _e, pregunta: copia, nueva: nueva),
    );
    if (!mounted) return;
    if (r == 'quitar') {
      if (copia.texto.trim().isEmpty || await _confirmar('¿Quitar «${_e.plantilla[k].texto}» de la plantilla? Los check-ins ya hechos la conservan.', si: 'Quitar')) {
        _e.quitar(k);
      }
      return;
    }
    if (r == 'listo') {
      _e.fijar(k, copia);
    } else if (nueva && _e.plantilla[k].texto.trim().isEmpty) {
      // Cerrada sin escribir nada: la nueva no se queda vacía en la lista.
      _e.quitar(k);
    }
  }

  Widget _barraGuardar() => Material(
        color: _papel,
        elevation: 8,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 2, bottom: 6),
                child: Text('Sin guardar', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _ambar)),
              ),
              Row(
            children: [
              Expanded(child: TextButton(
                key: const ValueKey('cp_descartar'),
                onPressed: _e.guardando
                    ? null
                    : () async {
                        if (await _confirmar('¿Descartar los cambios de la plantilla?', si: 'Descartar')) _e.descartar();
                      },
                child: const Text('Descartar', maxLines: 1, overflow: TextOverflow.ellipsis),
              )),
              const SizedBox(width: 6),
              Expanded(flex: 2, child: FilledButton(
                key: const ValueKey('cp_guardar'),
                onPressed: _e.guardando
                    ? null
                    : () async {
                        final error = await _e.guardar();
                        if (!mounted) return;
                        if (error == null) {
                          HapticFeedback.lightImpact();
                          _aviso('Plantilla guardada.');
                        } else {
                          _aviso(error, mal: true);
                        }
                      },
                style: FilledButton.styleFrom(backgroundColor: _verde, minimumSize: const Size(0, 46)),
                child: _e.guardando
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                    : const Text('Guardar plantilla', maxLines: 1, overflow: TextOverflow.ellipsis),
              )),
            ],
          ),
            ],
          ),
        ),
      );
}

/// El detalle de un check-in: cada respuesta (lo que es un problema, en rojo) con su foto, y la observación.
class _Detalle extends StatefulWidget {
  const _Detalle({required this.estado, required this.id, this.alCambiar});

  final CheckinPanelEstado estado;
  final int id;

  /// Se le cambió el paso a una de sus averías: lo de debajo (la bitácora, la hoja de esa avería) se tiene que poner al día.
  final VoidCallback? alCambiar;

  @override
  State<_Detalle> createState() => _DetalleState();
}

class _DetalleState extends State<_Detalle> {
  Map<String, dynamic>? _c;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() => _error = null);
    try {
      final c = await widget.estado.detalle(widget.id);
      if (mounted) setState(() => _c = c);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.sinRed ? '${e.avisoCorto}. Toca para reintentar.' : e.mensaje);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    if (c == null) return CargandoFicha(error: _error, alReintentar: _cargar);
    final v = aMapa(c['vehiculo']);
    final alertas = aInt(c['alertas']);
    final resp = aListaDeMapas(c['respuestas']);
    final conFoto = [for (final r in resp) if (aTexto(r['foto']).isNotEmpty) r];
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
      children: [
        Text('${aTexto(v['nombre'])}${aTexto(v['placa']).isEmpty ? '' : ' · ${aTexto(v['placa'])}'}', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: _tinta)),
        Text('${widget.estado.nombreDia(aTexto(c['fecha']))}, ${aTexto(c['hora'])}${aTexto(c['por']).isEmpty ? '' : ' · ${aTexto(c['por'])}'}', style: TextStyle(fontSize: 13, color: _gris)),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(color: alertas > 0 ? _ambarVelo : _verdeVelo, borderRadius: BorderRadius.circular(12)),
          child: Text(alertas > 0 ? '⚠ $alertas por revisar' : '✓ Todo bien', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: alertas > 0 ? _ambar : _verde)),
        ),
        const SizedBox(height: 4),
        for (final r in resp)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: _linea))),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(aTexto(r['pregunta']), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _gris)),
                if (aTexto(r['respuesta']).isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text('${aBool(r['mal']) ? '⚠ ' : ''}${aTexto(r['respuesta'])}',
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: aBool(r['mal']) ? _rojo : _tinta)),
                  ),
                if (aTexto(r['foto']).isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: GestureDetector(
                      onTap: () => verImagenes(
                        context,
                        [for (final f in conFoto) NetworkImage(urlDelSitio(aTexto(f['foto'])))],
                        inicial: conFoto.indexOf(r),
                        titulo: 'Check-in',
                        titulos: [for (final f in conFoto) '${aTexto(f['pregunta'])}${aTexto(f['respuesta']).isEmpty ? '' : ': ${aTexto(f['respuesta'])}'}'],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          color: const Color(0xFF0F172A),
                          height: 220,
                          width: double.infinity,
                          child: FotoDeRed(urlDelSitio(aTexto(r['foto'])), fit: BoxFit.cover),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        if (aTexto(c['observacion']).isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('Observación', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _tinta)),
          const SizedBox(height: 4),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: _suelo, borderRadius: BorderRadius.circular(12)),
            child: Text(aTexto(c['observacion']), style: TextStyle(fontSize: 14, color: _tinta, height: 1.4)),
          ),
        ],
        ..._averias(c),
      ],
    );
  }

  /// Las averías que se reportaron con este chequeo (0.9.43, 18 nov 2026: `averias` de `CheckinDiario::detalle`, como la
  /// hoja de la web): qué tiene, cómo va —reportada, en revisión, reparada o descartada— y, mientras sigue abierta, qué tan
  /// urgente es; la que ya se cerró se apaga un poco. Tocar una abre su hoja (`averias_panel.dart`: sus fotos, su
  /// historial y el paso siguiente), como la `tarjetaAveria` de la web; sin su número, solo sus fotos. Un servidor de
  /// antes no las trae: nada.
  List<Widget> _averias(Map<String, dynamic> c) {
    final averias = [for (final a in aListaDeMapas(c['averias'])) if (aTexto(a['descripcion']).trim().isNotEmpty) a];
    if (averias.isEmpty) return const [];
    List<String> fotosDe(Map<String, dynamic> a) {
      final todas = [for (final f in (a['fotos'] is List ? a['fotos'] as List : const [])) if (aTexto(f).trim().isNotEmpty) aTexto(f).trim()];
      return todas.isNotEmpty ? todas : [if (aTexto(a['foto']).trim().isNotEmpty) aTexto(a['foto']).trim()];
    }

    // Un solo visor con las fotos de todas; [desde] dice dónde empieza cada una.
    final imagenes = <ImageProvider>[];
    final titulos = <String>[];
    final desde = <int>[];
    for (final a in averias) {
      final fs = fotosDe(a);
      desde.add(fs.isEmpty ? -1 : imagenes.length);
      for (var j = 0; j < fs.length; j++) {
        imagenes.add(NetworkImage(urlDelSitio(fs[j])));
        titulos.add('Avería: ${aTexto(a['descripcion'])}${fs.length > 1 ? ' (${j + 1} de ${fs.length})' : ''}');
      }
    }
    Widget pastilla(String t, Color fondo, Color letra) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(999)),
          child: Text(t, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: letra)),
        );
    return [
      const SizedBox(height: 16),
      Text(averias.length == 1 ? 'Avería reportada' : '${averias.length} averías reportadas', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: _tinta)),
      const SizedBox(height: 8),
      for (var k = 0; k < averias.length; k++)
        Builder(builder: (context) {
          final a = averias[k];
          final fs = fotosDe(a);
          final estado = aTexto(a['estado']);
          final abierta = estado.isEmpty || estado == 'reportada' || estado == 'en_revision';
          final u = aTexto(a['urgencia']);
          final nombreU = aTexto(a['urgencia_label']).isNotEmpty ? aTexto(a['urgencia_label']) : u;
          final nombreE = aTexto(a['estado_label']).isNotEmpty ? aTexto(a['estado_label']) : estado;
          // El borde, del color fuerte de su urgencia y transparente: un tinte claro de noche se oscurece.
          final tenido = !abierta
              ? null
              : (u == 'parado' ? const Color(0xFFDC2626).withValues(alpha: 0.55) : (u == 'urgente' ? const Color(0xFFF59E0B).withValues(alpha: 0.6) : null));
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Opacity(
              opacity: abierta ? 1 : 0.8,
              child: Material(
                color: _papel,
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: tenido ?? _linea, width: tenido != null ? 1.5 : 1)),
                child: InkWell(
                  key: ValueKey('cp_averia_$k'),
                  onTap: aInt(a['id']) > 0
                      ? () async {
                          final alCambiar = widget.alCambiar;
                          final cambio = await abrirAveria(context, api: widget.estado.api, id: aInt(a['id']), hoy: widget.estado.hoy);
                          // Si se le cambió el paso, el detalle vuelve a leerla para que diga cómo va, y quien lo abrió lo sabe
                          // aunque el detalle ya se haya cerrado.
                          if (!cambio) return;
                          alCambiar?.call();
                          if (mounted) _cargar();
                        }
                      : (desde[k] >= 0 ? () => verImagenes(context, imagenes, inicial: desde[k], titulo: 'Avería', titulos: titulos) : null),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Row(
                      children: [
                        if (fs.isNotEmpty) ...[
                          SizedBox(
                            width: 64,
                            height: 64,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                ClipRRect(borderRadius: BorderRadius.circular(12), child: FotoDeRed(urlDelSitio(fs.first))),
                                if (fs.length > 1)
                                  Positioned(
                                    right: 4,
                                    bottom: 4,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                      decoration: BoxDecoration(color: const Color(0xBF0F172A), borderRadius: BorderRadius.circular(6)),
                                      child: Text('+${fs.length - 1}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white)),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                        ],
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(aTexto(a['descripcion']), style: TextStyle(fontSize: 15, height: 1.3, fontWeight: FontWeight.w800, color: _tinta)),
                              if (aTexto(a['reportada_por']).isNotEmpty)
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text('Reportada por ${aTexto(a['reportada_por'])}', style: TextStyle(fontSize: 12.5, color: _gris)),
                                ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  if (nombreE.isNotEmpty)
                                    switch (estado) {
                                      'reportada' => pastilla(nombreE, _rojoVelo, _rojo),
                                      'en_revision' => pastilla(nombreE, _acentoVelo, _acento),
                                      'reparada' => pastilla(nombreE, _verdeVelo, _verde),
                                      _ => pastilla(nombreE, _suelo, _gris),
                                    },
                                  if (abierta && nombreU.isNotEmpty)
                                    switch (u) {
                                      'parado' => pastilla(nombreU, _rojoVelo, _rojo),
                                      'urgente' => pastilla(nombreU, _ambarVelo, _ambar),
                                      _ => pastilla(nombreU, _suelo, _gris),
                                    },
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        }),
    ];
  }
}

/// Cambiar una pregunta: el texto, cómo se responde, las opciones (y cuáles son un problema), foto y obligatoria.
/// Devuelve 'listo' o 'quitar'; cerrada a secas, no cambia nada.
class _EditorPregunta extends StatefulWidget {
  const _EditorPregunta({required this.estado, required this.pregunta, required this.nueva});

  final CheckinPanelEstado estado;
  final PreguntaPlantilla pregunta;
  final bool nueva;

  @override
  State<_EditorPregunta> createState() => _EditorPreguntaState();
}

class _EditorPreguntaState extends State<_EditorPregunta> {
  PreguntaPlantilla get _p => widget.pregunta;
  late final _texto = TextEditingController(text: _p.texto);
  final _ops = <TextEditingController>[];

  @override
  void initState() {
    super.initState();
    _rehacerOps();
  }

  void _rehacerOps() {
    for (final c in _ops) {
      c.dispose();
    }
    _ops
      ..clear()
      ..addAll([for (final o in _p.opciones) TextEditingController(text: o.t)]);
  }

  @override
  void dispose() {
    _texto.dispose();
    for (final c in _ops) {
      c.dispose();
    }
    super.dispose();
  }

  void _leerOps() {
    _p.opciones = [for (var j = 0; j < _p.opciones.length; j++) (t: j < _ops.length ? _ops[j].text : _p.opciones[j].t, mal: _p.opciones[j].mal)];
  }

  void _listo() {
    _p.texto = _texto.text;
    _leerOps();
    final prueba = _p.copia();
    final falta = prueba.texto.trim().isEmpty
        ? 'Escribe la pregunta.'
        : (prueba.tipo == 'opciones' && prueba.opciones.where((o) => o.t.trim().isNotEmpty).length < 2 ? 'Pon al menos dos opciones.' : null);
    if (falta != null) {
      HapticFeedback.mediumImpact();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(falta), behavior: SnackBarBehavior.floating, backgroundColor: const Color(0xFF991B1B)));
      return;
    }
    Navigator.of(context).pop('listo');
  }

  @override
  Widget build(BuildContext context) {
    final fotoFija = _p.tipo == 'solo_foto';
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.88),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                child: Text(widget.nueva ? 'Nueva pregunta' : 'Cambiar la pregunta', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _tinta)),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
                  children: [
                    TextField(
                      key: const ValueKey('cp_e_texto'),
                      controller: _texto,
                      autofocus: widget.nueva,
                      maxLength: 120,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(labelText: 'La pregunta', hintText: 'Ej. Nivel de aceite', border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 6),
                    Text('¿Cómo se responde?', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _gris)),
                    const SizedBox(height: 6),
                    GridView.count(
                      crossAxisCount: 2,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                      childAspectRatio: 3.2,
                      children: [
                        for (final t in widget.estado.tipos)
                          _Tipo(
                            key: ValueKey('cp_e_tipo_${t.clave}'),
                            texto: t.nombre,
                            on: _p.tipo == t.clave,
                            alTocar: () => setState(() {
                              _leerOps();
                              _p.tipo = t.clave;
                              if (t.clave == 'opciones' && _p.opciones.length < 2) {
                                _p.opciones = [(t: 'Bien', mal: false), (t: 'Mal', mal: true)];
                                _rehacerOps();
                              }
                              if (t.clave == 'solo_foto') {
                                _p.conFoto = true;
                                _p.obligatoria = true;
                              }
                            }),
                          ),
                      ],
                    ),
                    if (_p.tipo == 'opciones') ...[
                      const SizedBox(height: 14),
                      Text('Las opciones · marca las que son un problema', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _gris)),
                      const SizedBox(height: 6),
                      for (var j = 0; j < _p.opciones.length; j++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            children: [
                              Expanded(
                                flex: 3,
                                child: TextField(
                                  key: ValueKey('cp_e_op_$j'),
                                  controller: _ops[j],
                                  maxLength: 40,
                                  decoration: InputDecoration(hintText: 'Opción ${j + 1}', isDense: true, counterText: '', border: const OutlineInputBorder()),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                flex: 2,
                                child: FilterChip(
                                key: ValueKey('cp_e_mal_$j'),
                                label: Text(_p.opciones[j].mal ? '⚠ Problema' : 'Problema', maxLines: 1, overflow: TextOverflow.ellipsis),
                                selected: _p.opciones[j].mal,
                                showCheckmark: false,
                                selectedColor: _rojoVelo,
                                labelStyle: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: _p.opciones[j].mal ? _rojo : _gris),
                                onSelected: (s) => setState(() {
                                  _leerOps();
                                  _p.opciones[j] = (t: _p.opciones[j].t, mal: s);
                                }),
                              ),
                              ),
                              IconButton(
                                tooltip: 'Quitar la opción',
                                onPressed: _p.opciones.length > 2
                                    ? () => setState(() {
                                          _leerOps();
                                          _p.opciones.removeAt(j);
                                          _rehacerOps();
                                        })
                                    : null,
                                icon: const Icon(Icons.close_rounded),
                              ),
                            ],
                          ),
                        ),
                      if (_p.opciones.length < widget.estado.topeOpciones)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            key: const ValueKey('cp_e_mas_op'),
                            onPressed: () => setState(() {
                              _leerOps();
                              _p.opciones.add((t: '', mal: false));
                              _rehacerOps();
                            }),
                            child: const Text('＋ Agregar opción'),
                          ),
                        ),
                    ],
                    const SizedBox(height: 6),
                    SwitchListTile(
                      key: const ValueKey('cp_e_foto'),
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Pedir foto', style: TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text(fotoFija ? 'Esta pregunta es solo la foto' : 'No deja seguir sin la foto'),
                      value: fotoFija || _p.conFoto,
                      onChanged: fotoFija ? null : (v) => setState(() => _p.conFoto = v),
                    ),
                    if (!fotoFija)
                      SwitchListTile(
                        key: const ValueKey('cp_e_obligatoria'),
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Obligatoria', style: TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: const Text('Hay que responderla para seguir'),
                        value: _p.obligatoria,
                        onChanged: (v) => setState(() => _p.obligatoria = v),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        key: const ValueKey('cp_e_quitar'),
                        onPressed: () => Navigator.of(context).pop('quitar'),
                        style: OutlinedButton.styleFrom(foregroundColor: _rojo, side: BorderSide(color: _rojoVelo), minimumSize: const Size.fromHeight(48)),
                        child: const Text('Quitar'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        key: const ValueKey('cp_e_listo'),
                        onPressed: _listo,
                        style: FilledButton.styleFrom(backgroundColor: _acento, minimumSize: const Size.fromHeight(48)),
                        child: const Text('Listo'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Tipo extends StatelessWidget {
  const _Tipo({super.key, required this.texto, required this.on, required this.alTocar});

  final String texto;
  final bool on;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) => Material(
        color: on ? _suelo : _papel,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: alTocar,
          child: Container(
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: on ? _tinta : _linea, width: on ? 2 : 1.5)),
            child: Text(texto, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: _tinta)),
          ),
        ),
      );
}

/// El motivo de rechazar un aviso: obligatorio, así que el botón no se enciende sin él.
class _NotaRechazo extends StatefulWidget {
  const _NotaRechazo();

  @override
  State<_NotaRechazo> createState() => _NotaRechazoState();
}

class _NotaRechazoState extends State<_NotaRechazo> {
  final _t = TextEditingController();

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final listo = _t.text.trim().isNotEmpty;
    return AlertDialog(
      title: const Text('Rechazar el aviso'),
      content: TextField(
        key: const ValueKey('cd_nota_rechazo'),
        controller: _t,
        autofocus: true,
        minLines: 2,
        maxLines: 4,
        maxLength: 500,
        textCapitalization: TextCapitalization.sentences,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(labelText: '¿Por qué se rechaza?', border: OutlineInputBorder()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
        FilledButton(
          key: const ValueKey('cd_confirmar_rechazo'),
          onPressed: listo ? () => Navigator.of(context).pop(_t.text.trim()) : null,
          style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB91C1C)),
          child: const Text('Rechazar'),
        ),
      ],
    );
  }
}

/// El detalle de un chequeo en su hoja, lo mismo que `_verDetalle`, para quien lo abre desde fuera de esta pantalla: la
/// bitácora del día, «Chequeo del día» y la hoja de una avería (app 0.9.43, 18 nov 2026). Devuelve si se le cambió el paso
/// a una de sus averías, para que lo de debajo se ponga al día.
Future<bool> abrirDetalleCheckin(BuildContext context, CheckinPanelEstado estado, int id) async {
  var cambio = false;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: _papel,
    builder: (_) => FractionallySizedBox(heightFactor: 0.9, child: _Detalle(estado: estado, id: id, alCambiar: () => cambio = true)),
  );
  return cambio;
}

/// El motivo de rechazar un aviso (`_NotaRechazo`), para los avisos que se resuelven desde la bitácora del día y desde
/// «Chequeo del día». Null si se canceló.
Future<String?> pedirNotaDeRechazo(BuildContext context) => showDialog<String>(context: context, builder: (_) => const _NotaRechazo());
