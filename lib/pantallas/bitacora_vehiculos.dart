import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api.dart';
import '../estado/bitacora_estado.dart';
import '../estado/checkin_panel_estado.dart';
import '../estado/control_diario_estado.dart';
import '../modelos/util.dart';
import '../ui/control_vehiculo_comun.dart';
import '../ui/ficha_comun.dart' show CargandoFicha, avisoCorto;
import '../ui/vistas_del_carro.dart' show vistasDelCarro;
import 'averias_panel.dart';
import 'checkin_panel.dart';
import 'control_diario.dart' show abrirAvisoNoSePudo, fechaCorta, fechaLarga;
import 'lavados_panel.dart';
import 'salidas_panel.dart';

// «Control diario de vehículo» de Mi panel como LA BITÁCORA DEL DÍA (app 0.9.43, 18 nov 2026), como la web desde su
// rediseño (`chat/checkin_diario_panel.blade.php`; el usuario la eligió entre tres porque es la más práctica):
//  - el día con ‹ › (nunca uno que no ha llegado);
//  - «Falta hoy»: carros sin chequeo, por lavar, averías abiertas y avisos por aprobar, cada uno a un toque de su
//    pantalla. Lo que falta HOY no va en rojo (el día no ha terminado); sí lo que no se hizo un día pasado, el lavado
//    vencido y la avería que no deja salir al carro;
//  - «Lo que pasó»: chequeos, salidas con su destino, lavados (y los empezados), averías y avisos, en orden de hora, lo
//    último primero, con su foto y su filtro; cada entrada abre su hoja;
//  - «Más»: salidas, ranking, historial de chequeos y plantilla.
// Ya no hay pestañas ni un «Poner aviso» en cada carro: en «Chequeo del día» cada carro se toca para actuar.
//
// Con un servidor de antes (su inicio no trae `lavado`), la entrada abre el panel de pestañas de siempre.

/// La entrada de «Control diario de vehículo» de Mi panel (18 nov 2026): lee el inicio del panel y elige, UNA vez y aquí,
/// entre la bitácora del día y el panel de pestañas de siempre (`CheckinPanelPantalla`), que sigue tal cual con un
/// servidor que no la tiene. Mi panel abre solo esta.
class ControlDiarioEntrada extends StatefulWidget {
  const ControlDiarioEntrada({super.key, required this.api, this.titulo = 'Control diario de vehículo'});

  final Api api;

  /// Lo que dice mientras lee el inicio: el título del cuadro de Mi panel que la abrió.
  final String titulo;

  @override
  State<ControlDiarioEntrada> createState() => _ControlDiarioEntradaState();
}

class _ControlDiarioEntradaState extends State<ControlDiarioEntrada> {
  Map<String, dynamic>? _inicio;
  String? _error;

  @override
  void initState() {
    super.initState();
    _leer();
  }

  Future<void> _leer() async {
    if (_inicio == null) {
      final cache = await widget.api.leerCache('/mi-panel/checkin-diario/inicio');
      if (cache != null && mounted && _inicio == null) {
        setState(() => _inicio = cache);
      }
    }
    try {
      final r = await widget.api.get('/mi-panel/checkin-diario/inicio');
      if (mounted) setState(() => _inicio = r);
    } on ApiError catch (e) {
      if (mounted && _inicio == null) {
        setState(() => _error = e.sinRed ? '${e.avisoCorto}. Toca para reintentar.' : e.mensaje);
      }
    }
  }

  void _reintentar() {
    setState(() => _error = null);
    _leer();
  }

  @override
  Widget build(BuildContext context) {
    final r = _inicio;
    if (r == null) {
      return Scaffold(
        backgroundColor: cv.suelo,
        body: SafeArea(
          child: Column(
            children: [
              CabeceraControl(titulo: widget.titulo),
              Expanded(child: CargandoFicha(error: _error, alReintentar: _error == null ? null : _reintentar)),
            ],
          ),
        ),
      );
    }
    return BitacoraEstado.esBitacora(r) ? BitacoraVehiculosPantalla(api: widget.api, inicio: r) : CheckinPanelPantalla(api: widget.api, inicio: r);
  }
}

/// La portada del panel: lo que falta y lo que pasó un día (`App\Vehiculos\Diario\Bitacora::del`).
class BitacoraVehiculosPantalla extends StatefulWidget {
  const BitacoraVehiculosPantalla({super.key, required this.api, required this.inicio, this.ahora});

  final Api api;

  /// El inicio del panel, ya leído por la entrada.
  final Map<String, dynamic> inicio;

  /// El reloj del teléfono (para las pruebas; si no, `DateTime.now`).
  final DateTime Function()? ahora;

  @override
  State<BitacoraVehiculosPantalla> createState() => _BitacoraVehiculosPantallaState();
}

class _BitacoraVehiculosPantallaState extends State<BitacoraVehiculosPantalla> {
  late final BitacoraEstado _e = BitacoraEstado(widget.api, widget.inicio);
  late final VigiaDelDia _vigia;

  @override
  void initState() {
    super.initState();
    _e.addListener(_alCambiar);
    _e.cargar();
    // Pasada la medianoche con la portada abierta, el día nuevo llega solo (como la web).
    _vigia = VigiaDelDia(aLaVista: _aLaVista, alVolver: _alVolver, cadaMinuto: () => _e.revisarDia(_ahora()));
  }

  @override
  void dispose() {
    _vigia.cerrar();
    _e.removeListener(_alCambiar);
    _e.cerrar();
    super.dispose();
  }

  DateTime _ahora() => (widget.ahora ?? DateTime.now)();

  bool _aLaVista() => mounted && (ModalRoute.of(context)?.isCurrent ?? true);

  /// Al volver a la app con la portada a la vista se pone al día; si el reloj ya pasó de día, preguntando por el nuevo.
  void _alVolver() {
    if (!_e.revisarDia(_ahora())) _e.cargar();
  }

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  /// Abre una pantalla del panel y, al volver, pone al día la bitácora: lo hecho allí cambia lo que falta (como
  /// `irVista('inicio')` de la web).
  Future<void> _ir(Widget pantalla) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => pantalla));
    if (mounted) await _e.cargar();
  }

  /// El chequeo donde se reportó una avería: dice si allí se cambió algo (otra avería, o la misma).
  Future<bool> _verChequeo(BuildContext ctx, int id) => abrirDetalleCheckin(ctx, _e.panel, id);

  Widget _lavados() => LavadosPanelPantalla(api: widget.api, hoy: _e.hoy, cada: _e.lavadoCada, vehiculos: _e.panel.vehiculos);

  Widget _averias() => AveriasPanelPantalla(api: widget.api, hoy: _e.hoy, vehiculos: _e.panel.vehiculos, alVerChequeo: _verChequeo);

  Widget _sola(String vista) => CheckinPanelPantalla(api: widget.api, estado: _e.panel, sola: vista);

  void _abrirPendiente(String clave) {
    switch (clave) {
      case 'chequeo':
        _ir(ChequeoDelDiaPantalla(api: widget.api, panel: _e.panel, fecha: _e.fecha, hoy: _e.hoy));
      case 'lavado':
        _ir(_lavados());
      case 'averias':
        _ir(_averias());
      case 'avisos':
        _ir(_sola('avisos'));
    }
  }

  Future<void> _elegirDia() async {
    final hoy = DateTime.tryParse(_e.hoy) ?? DateTime.now();
    final actual = DateTime.tryParse(_e.fecha) ?? hoy;
    final d = await showDatePicker(
      context: context,
      initialDate: actual.isAfter(hoy) ? hoy : actual,
      firstDate: DateTime(hoy.year - 2),
      lastDate: hoy,
      helpText: 'Ver la bitácora del día',
    );
    if (d == null || !mounted) return;
    await _e.irA(d);
  }

  @override
  Widget build(BuildContext context) {
    final (titulo, sub) = textoDelDia(_e.fecha, _e.hoy);
    return Scaffold(
      backgroundColor: cv.suelo,
      body: SafeArea(
        child: Column(
          children: [
            const CabeceraControl(titulo: 'Control diario de vehículo', sub: 'Lo que falta y lo que pasó en la flota'),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _e.cargar,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 32),
                  children: [
                    NavegadorDeDias(
                      prefijo: 'bt_dia',
                      titulo: titulo,
                      sub: sub,
                      alAntes: () => _e.moverDia(-1),
                      alDespues: _e.puedeAvanzar ? () => _e.moverDia(1) : null,
                      alElegir: _elegirDia,
                      cargando: _e.cargando && _e.datos != null,
                    ),
                    ..._cuerpo(),
                    const TituloControl('Más'),
                    _mas(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _cuerpo() {
    final out = <Widget>[];
    if (_e.error != null && !_e.cargando) {
      out.add(Padding(padding: const EdgeInsets.only(top: 14), child: ErrorTocable(_e.error!, alTocar: _e.cargar, conDatos: _e.datos != null)));
    }
    if (_e.datos == null) {
      if (_e.error == null) out.add(const _HuesosDeBitacora());
      return out;
    }
    out
      ..add(TituloControl(_e.esHoy ? 'Falta hoy' : 'Ese día', arriba: 18))
      ..add(_falta());
    final eventos = _e.eventos;
    out.add(TituloControl('Lo que pasó', cuenta: eventos.isEmpty ? '' : '${eventos.length}'));
    final chips = _e.chips;
    if (chips.isNotEmpty) {
      out.add(Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: ChipsDeControl(prefijo: 'bt_filtro', opciones: chips, elegida: _e.filtro, alElegir: _e.elegirFiltro),
      ));
    }
    if (eventos.isEmpty) {
      out.add(CajaVacia(
        titulo: _e.diaDeHoy ? 'Todavía no pasa nada hoy' : 'Ese día no se registró nada',
        texto: 'Aquí salen, a medida que pasan, los chequeos, las salidas con su destino, los lavados, las averías y los avisos de cada carro.',
      ));
    } else {
      final lista = _e.eventosFiltrados;
      for (final (i, e) in lista.indexed) {
        out.add(_entrada(e, ultima: i == lista.length - 1));
      }
    }
    return out;
  }

  // ── Lo que falta ───────────────────────────────────────────

  /// Los botones de lo que falta: tres en una fila; con las averías son cuatro, de dos en dos (en una tableta, en fila).
  Widget _falta() {
    final ps = _e.pendientes;
    return LayoutBuilder(builder: (context, caja) {
      final n = ps.length;
      final columnas = n >= 4 ? (caja.maxWidth >= 560 ? 4 : 2) : math.max(n, 1);
      final filas = <Widget>[];
      for (var i = 0; i < n; i += columnas) {
        final trozo = ps.sublist(i, math.min(i + columnas, n));
        filas.add(Padding(
          padding: EdgeInsets.only(top: i == 0 ? 0 : 10),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var j = 0; j < columnas; j++) ...[
                  if (j > 0) const SizedBox(width: 10),
                  Expanded(
                    child: j < trozo.length
                        ? _BotonFalta(p: trozo[j], compacto: columnas >= 3, alTocar: () => _abrirPendiente(trozo[j].clave))
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          ),
        ));
      }
      return Column(children: filas);
    });
  }

  // ── Lo que pasó ────────────────────────────────────────────

  /// Una entrada de la bitácora, como `entrada()` de la web: su color, su icono, qué pasó y su línea, y su foto.
  Widget _entrada(Map<String, dynamic> e, {required bool ultima}) {
    final tipo = aTexto(e['tipo']);
    final por = aTexto(e['por']).trim();
    final id = aInt(e['id']);
    void tocar() => _abrirEvento(e);
    if (tipo == 'salida') {
      return FilaDeLinea(
        hora: aTexto(e['hora']),
        tono: TonoControl.azul,
        icono: iconoControl('salir'),
        ultima: ultima,
        tarjeta: tarjetaDeSalida(e, alTocar: tocar, clave: 'bt_ev_salida_$id'),
      );
    }
    TonoControl tono;
    String icono, que;
    InlineSpan? linea;
    var fotos = <Widget>[];
    var clave = 'bt_ev_${tipo}_$id';
    InlineSpan conPor(InlineSpan antes) => TextSpan(children: [antes, if (por.isNotEmpty) TextSpan(text: ' · $por')]);
    switch (tipo) {
      case 'chequeo':
        final alertas = aInt(e['alertas']);
        tono = alertas > 0 ? TonoControl.ambar : TonoControl.verde;
        icono = alertas > 0 ? 'alerta' : 'check';
        que = 'Chequeo';
        linea = conPor(alertas > 0
            ? TextSpan(
                text: plural(alertas, 'cosa por revisar', 'cosas por revisar'),
                style: TextStyle(fontWeight: FontWeight.w800, color: tonoDe(TonoControl.ambar).tinta),
              )
            : const TextSpan(text: 'Todo bien'));
        if (aTexto(e['foto']).isNotEmpty) fotos = [Miniatura(aTexto(e['foto']), ancho: 52, alto: 52)];
      case 'lavado':
        tono = TonoControl.cian;
        icono = 'gota';
        que = 'Lavado';
        linea = conPor(TextSpan(text: 'Tardó ${tardo(aInt(e['minutos']))}'));
        final vistas = vistasDelCarro(e['vistas']);
        final p = vistas.isEmpty ? null : vistas.first;
        fotos = [
          if (p != null && p.antes.isNotEmpty) Miniatura(p.antes, ancho: 44, alto: 52, rotulo: 'Antes'),
          if (p != null && p.despues.isNotEmpty) Miniatura(p.despues, ancho: 44, alto: 52, rotulo: 'Después', despues: true),
        ];
      case 'lavando':
        tono = TonoControl.cian;
        icono = 'gota';
        que = 'Empezó a lavarse';
        linea = conPor(const TextSpan(text: 'Faltan las fotos de después'));
        if (aTexto(e['antes']).isNotEmpty) fotos = [Miniatura(aTexto(e['antes']), ancho: 52, alto: 52, rotulo: 'Antes')];
      case 'averia':
        final paso = aTexto(e['paso']);
        final leve = aTexto(e['urgencia']) == 'leve';
        tono = switch (paso) {
          'reparada' => TonoControl.verde,
          'reportada' => leve ? TonoControl.ambar : TonoControl.rojo,
          'en_revision' => TonoControl.azul,
          _ => TonoControl.neutro,
        };
        icono = paso == 'reparada' ? 'check' : 'llave';
        que = paso == 'reportada' ? 'Avería · ${aTexto(e['urgencia_label'])}' : 'Avería ${_e.nombreDeEstado(paso).toLowerCase()}';
        final nota = aTexto(e['nota']).trim();
        linea = TextSpan(children: [
          TextSpan(text: aTexto(e['descripcion'])),
          if (por.isNotEmpty) TextSpan(text: ' · $por'),
          if (paso != 'reportada' && nota.isNotEmpty) TextSpan(text: ' · «$nota»'),
        ]);
        if (aTexto(e['foto']).isNotEmpty) fotos = [Miniatura(aTexto(e['foto']), ancho: 52, alto: 52)];
        // Una misma avería sale una vez por cada paso del día: su clave es la del paso.
        clave = 'bt_ev_averia_${aInt(e['paso_id'])}';
      case 'aviso':
        final estado = aTexto(e['estado']);
        tono = estado == 'aprobado' ? TonoControl.azul : (estado == 'rechazado' ? TonoControl.rojo : TonoControl.ambar);
        icono = estado == 'aprobado' ? 'escudo' : 'alerta';
        que = estado == 'pendiente' ? 'Aviso por aprobar' : (estado == 'aprobado' ? 'Aviso aprobado' : 'Aviso rechazado');
        linea = conPor(TextSpan(text: '«${aTexto(e['motivo'])}»'));
      default:
        // Un tipo que esta app no conoce (lo que el servidor sume después) no se pinta: antes salía como «Aviso rechazado».
        // `BitacoraEstado.eventos` ya los deja fuera; esto es por si acaso.
        return const SizedBox.shrink();
    }
    return FilaDeLinea(
      hora: aTexto(e['hora']),
      tono: tono,
      icono: iconoControl(icono),
      ultima: ultima,
      tarjeta: TarjetaDeEvento(key: ValueKey(clave), que: que, tono: tono, vehiculo: aMapa(e['vehiculo']), linea: linea, fotos: fotos, alTocar: tocar),
    );
  }

  /// Lo que abre cada entrada, como la web: el chequeo, la salida, el lavado y la avería, su hoja; el lavado empezado, la
  /// pantalla de lavado; el aviso, su hoja con «Aprobar / Rechazar». Si en la hoja se cambió algo (el paso de una
  /// avería, también desde el chequeo), la bitácora se pone al día.
  Future<void> _abrirEvento(Map<String, dynamic> e) async {
    final id = aInt(e['id']);
    switch (aTexto(e['tipo'])) {
      case 'chequeo':
        if (await abrirDetalleCheckin(context, _e.panel, id) && mounted) await _e.cargar();
      case 'salida':
        await abrirDetalleSalida(context, widget.api, id, hoy: _e.hoy);
      case 'lavado':
        await abrirDetalleLavado(context, widget.api, id, hoy: _e.hoy);
      case 'lavando':
        await _ir(_lavados());
      case 'averia':
        final cambio = await abrirAveria(context, api: widget.api, id: id, hoy: _e.hoy, alVerChequeo: _verChequeo);
        if (cambio && mounted) await _e.cargar();
      case 'aviso':
        await _verAviso(e);
    }
  }

  Future<void> _verAviso(Map<String, dynamic> a) async {
    final pendiente = aTexto(a['estado']) == 'pendiente' && _e.control.puedeAprobar;
    final accion = await abrirHojaControl<String>(
      context,
      alta: false,
      builder: (ctx) => HojaControl(
        ajustada: true,
        titulo: 'Aviso',
        sub: '${nombreYPlaca(aMapa(a['vehiculo']))} · ${diaRelativo(aTexto(a['fecha']), _e.hoy)}',
        hijos: [CajaDeAviso(a)],
        pie: pendiente
            ? BotonesDeAviso.del(
                _e.control,
                prefijo: 'bt_aviso',
                alRechazar: () => Navigator.of(ctx).pop('rechazar'),
                alAprobar: () => Navigator.of(ctx).pop('aprobar'),
              )
            : null,
      ),
    );
    if (accion == null || !mounted) return;
    if (await resolverAvisoDesde(context, _e.control, a, aprobar: accion == 'aprobar') && mounted) await _e.cargar();
  }

  // ── Más ────────────────────────────────────────────────────

  Widget _mas() {
    final preguntas = _e.panel.plantilla.length;
    final filas = <Widget>[
      if (_e.haySalidas)
        _filaMas('salidas', 'carro', 'Salidas', 'Día por día, a dónde salió cada carro',
            () => _ir(SalidasPanelPantalla(api: widget.api, hoy: _e.hoy, vehiculos: _e.panel.vehiculos))),
      _filaMas('ranking', 'copa', 'Ranking', 'Por carro y por quien hace el chequeo', () => _ir(_sola('ranking'))),
      _filaMas('historial', 'historial', 'Historial de chequeos', 'Cualquier día, con sus fotos', () => _ir(_sola('checkins'))),
      _filaMas('plantilla', 'lista', 'Plantilla del chequeo', '${plural(preguntas, 'pregunta', 'preguntas')}${_e.panel.puedeEditar ? ' · toca para cambiarla' : ''}',
          () => _ir(_sola('plantilla'))),
    ];
    return Material(
      color: cv.papel,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: cv.linea)),
      child: Column(
        children: [
          for (final (i, f) in filas.indexed) ...[
            if (i > 0) Divider(height: 1, thickness: 1, indent: 64, color: cv.raya),
            f,
          ],
        ],
      ),
    );
  }

  Widget _filaMas(String clave, String icono, String titulo, String sub, VoidCallback alTocar) => InkWell(
        key: ValueKey('bt_mas_$clave'),
        onTap: alTocar,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                IconoEnCaja(iconoControl(icono), TonoControl.neutro),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(titulo, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: cv.tinta, height: 1.25)),
                      Text(sub, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: cv.gris)),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: cv.tenue),
              ],
            ),
          ),
        ),
      );
}

/// Un botón de «Falta hoy» (`.cv-f` de la web): su icono, el número grande (o ✓), lo que cuenta y el detalle abajo. Ámbar
/// y rojo llevan su anillo; el gris apaga el número.
class _BotonFalta extends StatelessWidget {
  const _BotonFalta({required this.p, required this.compacto, required this.alTocar});

  final Pendiente p;

  /// Tres en una fila: un poco más apretado.
  final bool compacto;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final t = tonoDe(p.tono);
    final anillo = p.tono == TonoControl.ambar || p.tono == TonoControl.rojo ? t.borde : null;
    final numero = switch (p.tono) {
      TonoControl.verde || TonoControl.ambar || TonoControl.rojo => t.tinta,
      TonoControl.gris => cv.tenue,
      _ => cv.tinta,
    };
    return Apretable(
      key: ValueKey('bt_falta_${p.clave}'),
      alTocar: alTocar,
      radio: 18,
      borde: anillo,
      grosor: anillo == null ? 1 : 1.5,
      etiqueta: p.etiqueta,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: compacto ? 132 : 118),
        child: Padding(
          padding: EdgeInsets.all(compacto ? 11 : 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconoEnCaja(iconoControl(p.icono), p.tono == TonoControl.gris ? TonoControl.neutro : p.tono, lado: 34, radio: 11, tamanio: 18),
              const SizedBox(height: 10),
              SizedBox(
                height: 30,
                child: p.numero.isEmpty
                    ? Icon(Icons.check_rounded, size: 28, color: t.tinta)
                    : Text(
                        p.numero,
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: compacto ? 27 : 30,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -1,
                          height: 1,
                          color: numero,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
              ),
              const SizedBox(height: 5),
              Text(p.titulo, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: cv.tinta, height: 1.2)),
              const Spacer(),
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(p.detalle, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: cv.gris, height: 1.3)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Los huecos de la portada mientras llega el día: los botones de lo que falta y unas entradas.
class _HuesosDeBitacora extends StatelessWidget {
  const _HuesosDeBitacora();

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.only(top: 18),
        child: Column(
          children: [
            Row(children: [Expanded(child: Hueso(alto: 118, radio: 18)), SizedBox(width: 10), Expanded(child: Hueso(alto: 118, radio: 18))]),
            SizedBox(height: 10),
            Row(children: [Expanded(child: Hueso(alto: 118, radio: 18)), SizedBox(width: 10), Expanded(child: Hueso(alto: 118, radio: 18))]),
            SizedBox(height: 26),
            HuesosDeLista(alto: 76),
          ],
        ),
      );
}

/// El aviso de que no se pudo hacer el chequeo, como `motivoHtml` de la web: en qué está, el motivo, quién lo puso y
/// cuándo, y quién lo resolvió con su nota.
class CajaDeAviso extends StatelessWidget {
  const CajaDeAviso(this.aviso, {super.key});

  final Map<String, dynamic> aviso;

  @override
  Widget build(BuildContext context) {
    final a = aviso;
    final estado = aTexto(a['estado']);
    // La pastilla dice en qué está el aviso; «Aviso» ya lo dice la hoja.
    final (que, tono) = switch (estado) {
      'rechazado' => ('Rechazado', TonoControl.rojo),
      'aprobado' => ('Justificado', TonoControl.azul),
      _ => ('Por aprobar', TonoControl.ambar),
    };
    final por = aTexto(a['por']).trim(), cuando = aTexto(a['cuando']).trim();
    final resuelto = aTexto(a['resuelto_por']).trim(), nota = aTexto(a['nota']).trim();
    final pie = [
      'Lo puso ${por.isEmpty ? '—' : por}${cuando.isEmpty ? '' : ', $cuando'}',
      if (resuelto.isNotEmpty) '${estado == 'aprobado' ? 'lo aprobó' : 'lo rechazó'} $resuelto',
      if (nota.isNotEmpty) '«$nota»',
    ].join(' · ');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: cv.hueco, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PastillaControl(que, tono),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('«${aTexto(a['motivo'])}»', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: cv.tinta, height: 1.35)),
          ),
          Padding(padding: const EdgeInsets.only(top: 4), child: Text(pie, style: TextStyle(fontSize: 12.5, color: cv.gris, height: 1.35))),
        ],
      ),
    );
  }
}

/// «Rechazar» y «✓ Aprobar» de un aviso, abajo de su hoja. Apagados mientras se guarda otro aviso ([activos]), como los
/// de la pestaña «Avisos»: con la red lenta, aprobar otro enseguida decía «aprobado» sin haberse mandado.
class BotonesDeAviso extends StatelessWidget {
  const BotonesDeAviso({super.key, required this.alRechazar, required this.alAprobar, this.prefijo = 'aviso', this.activos = true});

  final VoidCallback alRechazar;
  final VoidCallback alAprobar;
  final String prefijo;
  final bool activos;

  /// Los de un aviso de [control]: se apagan solos mientras `resolviendo` y vuelven al terminar.
  static Widget del(ControlDiarioEstado control, {required VoidCallback alRechazar, required VoidCallback alAprobar, String prefijo = 'aviso'}) =>
      ListenableBuilder(
        listenable: control,
        builder: (_, __) => BotonesDeAviso(prefijo: prefijo, activos: !control.resolviendo, alRechazar: alRechazar, alAprobar: alAprobar),
      );

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(
            child: OutlinedButton(
              key: ValueKey('${prefijo}_rechazar'),
              onPressed: activos ? alRechazar : null,
              style: OutlinedButton.styleFrom(
                foregroundColor: cv.rojo,
                side: BorderSide(color: tonoDe(TonoControl.rojo).velo, width: 1.5),
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: const Text('Rechazar', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton(
              key: ValueKey('${prefijo}_aprobar'),
              onPressed: activos ? alAprobar : null,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF15803D),
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: const Text('✓ Aprobar', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ),
        ],
      );
}

/// Aprueba o rechaza un aviso con el control del día (`ControlDiarioEstado.resolver`, el de la pestaña «Avisos»):
/// rechazarlo pide antes la nota. Dice cómo quedó abajo; devuelve si se resolvió. Con otro aviso guardándose no hace nada
/// (ni pide la nota, que se perdería): lo dice, y `resolver` tampoco lo toma por hecho.
Future<bool> resolverAvisoDesde(BuildContext context, ControlDiarioEstado c, Map<String, dynamic> a, {required bool aprobar}) async {
  if (c.resolviendo) {
    avisoCorto(context, avisoOcupado, mal: true);
    return false;
  }
  var nota = '';
  if (!aprobar) {
    final n = await pedirNotaDeRechazo(context);
    if (n == null || !context.mounted) return false;
    nota = n;
  }
  final error = await c.resolver(aInt(a['id']), aprobar: aprobar, nota: nota);
  if (!context.mounted) return error == null;
  if (error == null) HapticFeedback.lightImpact();
  avisoCorto(context, error ?? (aprobar ? 'Aviso aprobado: ese día queda justificado.' : 'Aviso rechazado: ese día cuenta como no hecho.'), mal: error != null);
  return error == null;
}

// ── El chequeo del día ───────────────────────────────────────

/// En qué está un carro un día, como `ESTADO` de la web: su texto, su color y su icono, y lo que lo explica en su hoja.
({String texto, TonoControl tono, TonoControl icono, String dibujo, String explica}) estadoDelCarro(String estado) => switch (estado) {
      'hecho' => (texto: 'Hecho', tono: TonoControl.verde, icono: TonoControl.verde, dibujo: 'check', explica: 'Tiene su chequeo.'),
      'falta' => (texto: 'No se le hizo', tono: TonoControl.rojo, icono: TonoControl.rojo, dibujo: 'alerta', explica: 'No se le hizo el chequeo ese día.'),
      'aviso_pendiente' => (
          texto: 'Aviso por aprobar',
          tono: TonoControl.ambar,
          icono: TonoControl.ambar,
          dibujo: 'alerta',
          explica: 'Tiene un aviso de que no se pudo hacer, por aprobar.'
        ),
      'justificado' => (
          texto: 'Justificado',
          tono: TonoControl.azul,
          icono: TonoControl.azul,
          dibujo: 'escudo',
          explica: 'No se le hizo, con un aviso aprobado: no cuenta en contra.'
        ),
      'libre' => (texto: 'Domingo', tono: TonoControl.gris, icono: TonoControl.neutro, dibujo: 'luna', explica: 'Domingo: no lleva chequeo.'),
      'sin_control' => (texto: 'Sin control', tono: TonoControl.gris, icono: TonoControl.neutro, dibujo: 'reloj', explica: 'Ese día no había control diario.'),
      _ => (texto: 'Por hacer', tono: TonoControl.gris, icono: TonoControl.neutro, dibujo: 'reloj', explica: 'Todavía no tiene su chequeo de hoy.'),
    };

/// El orden de «Chequeo del día» (`ORDEN` de la web, como la lista de Asistencias): lo que falta primero.
const _ordenDelDia = ['falta', 'aviso_pendiente', 'pendiente', 'justificado', 'hecho', 'libre', 'sin_control'];

/// «Chequeo del día» (`v_chequeo` de la web): el avance del día y cada carro en una fila, lo que falta primero. Tocar un
/// carro con chequeo abre el chequeo; sin él, su hoja, con «Poner aviso» o «Aprobar / Rechazar» según el caso. El día es
/// el que se mira en la bitácora.
class ChequeoDelDiaPantalla extends StatefulWidget {
  const ChequeoDelDiaPantalla({super.key, required this.api, required this.panel, required this.fecha, this.hoy = ''});

  final Api api;

  /// El panel de la bitácora: su control del día, quién avisa, quién aprueba y el detalle de un chequeo.
  final CheckinPanelEstado panel;
  final String fecha;
  final String hoy;

  @override
  State<ChequeoDelDiaPantalla> createState() => _ChequeoDelDiaPantallaState();
}

class _ChequeoDelDiaPantallaState extends State<ChequeoDelDiaPantalla> {
  ControlDiarioEstado get _c => widget.panel.control;

  @override
  void initState() {
    super.initState();
    _c.addListener(_alCambiar);
    _c.cargarDia(widget.fecha);
  }

  @override
  void dispose() {
    _c.removeListener(_alCambiar);
    super.dispose();
  }

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  /// El día del control, solo si es el de esta pantalla: el de otra visita no se enseña mientras llega este.
  Map<String, dynamic>? get _dia {
    final d = _c.dia;
    if (d == null) return null;
    return widget.fecha.isEmpty || aTexto(d['fecha']) == widget.fecha ? d : null;
  }

  /// Con el día ya leído lo dice el servidor: pasada la medianoche, el hoy con que se abrió ya no lo es.
  bool get _esHoy {
    final d = _dia;
    return d != null ? aBool(d['hoy']) : widget.fecha.isNotEmpty && widget.fecha == widget.hoy;
  }

  Future<void> _recargar() => _c.cargarDia(widget.fecha);

  @override
  Widget build(BuildContext context) {
    final d = _dia;
    final hijos = <Widget>[];
    final error = _c.errorDia != null && !_c.cargandoDia ? _c.errorDia : null;
    if (d == null) {
      hijos.add(error != null ? ErrorTocable(error, alTocar: _recargar) : const HuesosDeLista(alto: 64));
    } else {
      // Si la recarga falla, se dice: lo de abajo es de la vez anterior.
      if (error != null) hijos.add(Padding(padding: const EdgeInsets.only(bottom: 12), child: ErrorTocable(error, alTocar: _recargar, conDatos: true)));
      hijos.add(_resumen(d));
      final lista = aListaDeMapas(d['vehiculos']).toList()
        ..sort((a, b) {
          int lugar(Map<String, dynamic> v) {
            final k = _ordenDelDia.indexOf(aTexto(v['estado']));
            return k < 0 ? _ordenDelDia.length : k;
          }

          final x = lugar(a).compareTo(lugar(b));
          return x != 0 ? x : aTexto(a['nombre']).toLowerCase().compareTo(aTexto(b['nombre']).toLowerCase());
        });
      hijos.add(lista.isEmpty
          ? const CajaVacia(titulo: 'No hay vehículos activos', texto: 'Se agregan en Control de vehículos.')
          : Material(
              color: cv.papel,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: cv.linea)),
              child: Column(
                children: [
                  for (final (i, v) in lista.indexed) ...[
                    if (i > 0) Divider(height: 1, thickness: 1, indent: 64, color: cv.raya),
                    _fila(v),
                  ],
                ],
              ),
            ));
    }
    final f = widget.fecha;
    return Scaffold(
      backgroundColor: cv.suelo,
      body: SafeArea(
        child: Column(
          children: [
            CabeceraControl(titulo: 'Chequeo del día', sub: f.isEmpty ? '' : (_esHoy ? 'Hoy, ${fechaLarga(f)}' : fechaLarga(f))),
            if (_c.cargandoDia && d != null) const LinearProgressIndicator(minHeight: 2),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _recargar,
                child: ListView(padding: const EdgeInsets.fromLTRB(14, 14, 14, 32), children: hijos),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// El avance del día (`.cv-avance`): cuántos con su chequeo, la barra y lo que queda. Lo que falta hoy, en gris.
  Widget _resumen(Map<String, dynamic> d) {
    if (!aBool(d['habil'])) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: CajaVacia(titulo: 'Domingo: no lleva chequeo', texto: _esHoy ? 'Los chequeos que se hagan hoy quedan igual.' : 'Se ven los chequeos que se hicieron.'),
      );
    }
    final r = aMapa(d['resumen']);
    final total = aInt(r['total']), hechos = aInt(r['hechos']);
    if (total == 0) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: CajaVacia(titulo: 'Ese día no había control diario', texto: 'Empezó el ${fechaCorta(_c.desde)}: se ven solo los chequeos que se hicieron.'),
      );
    }
    final sin = aInt(r['pendientes']) + aInt(r['faltas']);
    final avisos = aInt(r['avisos']), justificados = aInt(r['justificados']);
    return CajaControl(
      key: const ValueKey('cdd_resumen'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Un solo texto: con la letra grande del teléfono, «con su chequeo» baja de línea en vez de salirse.
          Text.rich(
            TextSpan(children: [
              TextSpan(
                text: '$hechos de $total',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -0.4, color: cv.tinta, fontFeatures: const [FontFeature.tabularFigures()]),
              ),
              TextSpan(text: '  con su chequeo', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: cv.suave)),
            ]),
          ),
          Padding(padding: const EdgeInsets.symmetric(vertical: 10), child: BarraDeAvance(hechos / total)),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (sin > 0) PastillaControl(_esHoy ? '$sin por hacer' : (sin == 1 ? '1 no se hizo' : '$sin no se hicieron'), _esHoy ? TonoControl.gris : TonoControl.rojo),
              if (avisos > 0) PastillaControl(plural(avisos, 'aviso por aprobar', 'avisos por aprobar'), TonoControl.ambar),
              if (justificados > 0) PastillaControl(plural(justificados, 'justificado', 'justificados'), TonoControl.azul),
              // Con justificados no todos lo tienen: «Nada pendiente» (como la web).
              if (sin == 0 && avisos == 0) PastillaControl(justificados > 0 ? 'Nada pendiente' : 'Todos con su chequeo', TonoControl.verde),
            ],
          ),
        ],
      ),
    );
  }

  /// Un carro en su fila (`filaDia` de la web): con chequeo, cuándo y quién, y si salió algo por revisar; sin él, en qué
  /// está y el motivo de su aviso.
  Widget _fila(Map<String, dynamic> v) {
    final e = estadoDelCarro(aTexto(v['estado']));
    final c = v['checkin'] is Map ? aMapa(v['checkin']) : null;
    final a = v['aviso'] is Map ? aMapa(v['aviso']) : null;
    final alertas = aInt(c?['alertas']);
    final partes = <String>[aTexto(v['placa'])];
    if (c != null) {
      partes.addAll([aTexto(c['hora']), aTexto(c['por']), if (aInt(c['cuantos']) > 1) '${aInt(c['cuantos'])} chequeos']);
    } else if (a != null && aTexto(a['motivo']).isNotEmpty) {
      partes.add('«${aTexto(a['motivo'])}»');
    }
    final tonoIcono = c != null ? (alertas > 0 ? TonoControl.ambar : TonoControl.verde) : e.icono;
    final dibujo = c != null ? (alertas > 0 ? 'alerta' : 'check') : e.dibujo;
    final chip = c != null
        ? PastillaControl(alertas > 0 ? '$alertas por revisar' : 'Todo bien', alertas > 0 ? TonoControl.ambar : TonoControl.verde)
        : PastillaControl(e.texto, e.tono);
    return InkWell(
      key: ValueKey('cdd_carro_${aInt(v['id'])}'),
      onTap: () => _tocar(v),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        child: Row(
          children: [
            IconoEnCaja(iconoControl(dibujo), tonoIcono),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(aTexto(v['nombre']), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: cv.tinta, height: 1.25)),
                  Text(partes.where((x) => x.trim().isNotEmpty).join(' · '),
                      maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: cv.gris, height: 1.3)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            chip,
            Icon(Icons.chevron_right_rounded, color: cv.tenue),
          ],
        ),
      ),
    );
  }

  /// Cada carro se toca para actuar (`verCarroDia` de la web): con chequeo, el chequeo; sin él, su hoja.
  Future<void> _tocar(Map<String, dynamic> v) async {
    final c = v['checkin'];
    if (c is Map && aInt(c['id']) > 0) {
      await abrirDetalleCheckin(context, widget.panel, aInt(c['id']));
      return;
    }
    final e = estadoDelCarro(aTexto(v['estado']));
    final a = v['aviso'] is Map ? aMapa(v['aviso']) : null;
    final avisar = _c.sePuedeAvisar(v) && !(a != null && aTexto(a['estado']) == 'pendiente');
    final aprobar = !avisar && a != null && aTexto(a['estado']) == 'pendiente' && _c.puedeAprobar;
    final accion = await abrirHojaControl<String>(
      context,
      alta: false,
      builder: (ctx) => HojaControl(
        ajustada: true,
        titulo: nombreYPlaca(v),
        sub: diaRelativo(widget.fecha, widget.hoy),
        hijos: [
          Row(
            children: [
              IconoEnCaja(iconoControl(e.dibujo), e.icono, lado: 42),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(e.texto, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: cv.tinta)),
                    Text(e.explica, style: TextStyle(fontSize: 13, color: cv.gris, height: 1.35)),
                  ],
                ),
              ),
            ],
          ),
          if (a != null) Padding(padding: const EdgeInsets.only(top: 12), child: CajaDeAviso(a)),
        ],
        pie: avisar
            ? FilledButton(
                key: const ValueKey('cdd_poner_aviso'),
                onPressed: () => Navigator.of(ctx).pop('avisar'),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFB45309),
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: const Text('⚠ Poner aviso de que no se pudo', style: TextStyle(fontWeight: FontWeight.w800)),
              )
            : (aprobar
                ? BotonesDeAviso.del(_c, prefijo: 'cdd', alRechazar: () => Navigator.of(ctx).pop('rechazar'), alAprobar: () => Navigator.of(ctx).pop('aprobar'))
                : null),
      ),
    );
    if (accion == null || !mounted) return;
    if (accion == 'avisar') {
      final msg = await abrirAvisoNoSePudo(context, api: widget.api, fecha: widget.fecha, motivos: _c.motivos, fijo: v, esHoy: _esHoy);
      if (msg == null || !mounted) return;
      avisoCorto(context, msg);
      await _recargar();
    } else if (a != null) {
      // `resolver` pone al día este mismo día al terminar.
      await resolverAvisoDesde(context, _c, a, aprobar: accion == 'aprobar');
    }
  }
}
