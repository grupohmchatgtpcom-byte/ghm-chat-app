import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/api.dart';
import '../estado/averias_panel_estado.dart';
import '../estado/bitacora_estado.dart' show TonoControl;
import '../modelos/fichas.dart' show urlDelSitio;
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/control_vehiculo_comun.dart';
import '../ui/ficha_comun.dart' show CargandoFicha, FotoDeRed;
import 'control_diario.dart' show fechaCorta;
import 'visor_imagenes.dart';

// «Averías» del control diario de vehículo (app 0.9.43, 18 nov 2026), como la pantalla de la web
// (`chat/checkin_diario_panel.blade.php`, `cargarAverias`/`verAveria`): los filtros Abiertas, Reparadas, Descartadas y
// Todas, y por carro; las abiertas, lo que no deja salir al carro primero. La hoja de cada una tiene sus fotos, qué tiene,
// el historial (quién y cuándo) y los botones del paso siguiente, que salen de su `sigue`: reparada y descartada son el
// final. Descartarla pide el motivo; la nota sola, su texto. El paso se cambia SOLO por `averias/{id}/seguir`.

/// Abre el chequeo donde se reportó una avería (`abrirDetalleCheckin` de `checkin_panel.dart`, con el estado del panel).
typedef VerChequeo = Future<void> Function(BuildContext context, int diarioId);

/// El color del estado de una avería y el de su urgencia (`AV_CHIP` y `AV_URG` de la web).
TonoControl tonoDeEstadoDeAveria(String estado) => switch (estado) {
      'reportada' => TonoControl.rojo,
      'en_revision' => TonoControl.azul,
      'reparada' => TonoControl.verde,
      _ => TonoControl.gris,
    };

TonoControl tonoDeUrgencia(String urgencia) => switch (urgencia) {
      'parado' => TonoControl.rojo,
      'urgente' => TonoControl.ambar,
      _ => TonoControl.gris,
    };

class AveriasPanelPantalla extends StatefulWidget {
  const AveriasPanelPantalla({super.key, required this.api, this.hoy = '', this.vehiculos = const [], this.alVerChequeo, this.estado});

  final Api api;

  /// La fecha de hoy del servidor, para decir «hoy» en el historial.
  final String hoy;

  /// Los carros del filtro (`vehiculos` del inicio del panel).
  final List<Map<String, dynamic>> vehiculos;
  final VerChequeo? alVerChequeo;

  /// Para las pruebas.
  final AveriasPanelEstado? estado;

  @override
  State<AveriasPanelPantalla> createState() => _AveriasPanelPantallaState();
}

class _AveriasPanelPantallaState extends State<AveriasPanelPantalla> {
  late final AveriasPanelEstado _e = widget.estado ?? AveriasPanelEstado(widget.api);

  @override
  void initState() {
    super.initState();
    _e.addListener(_alCambiar);
    _e.cargar();
  }

  @override
  void dispose() {
    _e.removeListener(_alCambiar);
    _e.cerrar();
    super.dispose();
  }

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  Future<void> _abrir(Map<String, dynamic> a) async {
    final cambio = await abrirAveria(context, api: widget.api, id: aInt(a['id']), hoy: widget.hoy, alVerChequeo: widget.alVerChequeo);
    if (cambio && mounted) await _e.cargar();
  }

  @override
  Widget build(BuildContext context) {
    final abiertas = aInt(_e.abiertas['total']);
    final lista = _e.averias;
    final hijos = <Widget>[
      ChipsDeControl(
        prefijo: 'av_ver',
        opciones: [for (final (k, nombre) in filtrosDeAverias) (clave: k, nombre: nombre, n: k == 'abiertas' ? abiertas : 0)],
        elegida: _e.ver,
        alElegir: _e.elegir,
      ),
      const SizedBox(height: 10),
      SelectorDeCarro(key: const ValueKey('av_vehiculo'), vehiculos: widget.vehiculos, valor: _e.vehiculo, alElegir: _e.elegirVehiculo),
      const SizedBox(height: 14),
    ];
    if (lista == null) {
      hijos.add(_e.error != null && !_e.cargando ? ErrorTocable(_e.error!, alTocar: _e.cargar) : const HuesosDeLista(alto: 86));
    } else if (lista.isEmpty) {
      hijos.add(CajaVacia(
        titulo: switch (_e.ver) {
          'abiertas' => 'Ninguna avería abierta',
          'reparada' => 'Ninguna reparada todavía',
          'descartada' => 'Ninguna descartada',
          _ => 'Sin averías',
        },
        texto: 'Las averías se reportan al final del chequeo diario, con su foto y qué tan urgente es.',
      ));
    } else {
      if (_e.error != null) hijos.add(Padding(padding: const EdgeInsets.only(bottom: 12), child: ErrorTocable(_e.error!, alTocar: _e.cargar)));
      for (final a in lista) {
        hijos.add(TarjetaDeAveria(averia: a, alTocar: () => _abrir(a)));
      }
    }
    return Scaffold(
      backgroundColor: cv.suelo,
      body: SafeArea(
        child: Column(
          children: [
            const CabeceraControl(titulo: 'Averías', sub: 'Las reportadas en el chequeo diario, hasta que se reparen'),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _e.cargar,
                child: ListView(padding: const EdgeInsets.fromLTRB(14, 14, 14, 32), children: hijos),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Una avería en una lista (`tarjetaAveria` de la web): su primera foto (y cuántas más), qué tiene, el carro, hace cuánto y
/// quién, y sus chips. Abierta, el anillo dice su urgencia; cerrada, se apaga un poco.
class TarjetaDeAveria extends StatelessWidget {
  const TarjetaDeAveria({super.key, required this.averia, required this.alTocar});

  final Map<String, dynamic> averia;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final a = averia;
    final abierta = averiaAbierta(a);
    final urgencia = aTexto(a['urgencia']);
    final anillo = !abierta ? null : (urgencia == 'parado' ? tonoDe(TonoControl.rojo).borde : (urgencia == 'urgente' ? tonoDe(TonoControl.ambar).borde : null));
    final fotos = a['fotos'] is List ? (a['fotos'] as List).length : 0;
    final v = aMapa(a['vehiculo']);
    final por = aTexto(a['reportada_por']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Opacity(
        opacity: abierta ? 1 : 0.8,
        child: Apretable(
          key: ValueKey('av_averia_${aInt(a['id'])}'),
          escala: 0.985,
          borde: anillo,
          grosor: anillo == null ? 1 : 1.5,
          alTocar: alTocar,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 6, 10),
            child: Row(
              children: [
                SizedBox(
                  width: 64,
                  height: 64,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Miniatura(aTexto(a['foto']), radio: 12),
                      if (fotos > 1)
                        Positioned(
                          right: 4,
                          bottom: 4,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5),
                            decoration: BoxDecoration(color: const Color(0xBF0F172A), borderRadius: BorderRadius.circular(6)),
                            child: Text('+${fotos - 1}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white)),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(aTexto(a['descripcion']), maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: cv.tinta, height: 1.3)),
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          [nombreYPlaca(v), haceDias(aInt(a['dias'])), if (por.isNotEmpty) por].join(' · '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5, color: cv.gris, height: 1.35),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: [
                            PastillaControl(aTexto(a['estado_label']), tonoDeEstadoDeAveria(aTexto(a['estado']))),
                            if (abierta && aTexto(a['urgencia_label']).isNotEmpty) PastillaControl(aTexto(a['urgencia_label']), tonoDeUrgencia(urgencia)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: cv.tenue),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// La hoja de una avería: sus fotos, qué tiene, su estado y su urgencia, el historial y los botones del paso siguiente.
/// Devuelve si se cambió algo, para poner al día lo que hay debajo (la lista, la bitácora).
Future<bool> abrirAveria(BuildContext context, {required Api api, required int id, String hoy = '', VerChequeo? alVerChequeo}) async {
  var cambio = false;
  await abrirHojaControl<void>(context, builder: (_) => _HojaAveria(api: api, id: id, hoy: hoy, alVerChequeo: alVerChequeo, alCambiar: () => cambio = true));
  return cambio;
}

class _HojaAveria extends StatefulWidget {
  const _HojaAveria({required this.api, required this.id, required this.hoy, required this.alVerChequeo, required this.alCambiar});

  final Api api;
  final int id;
  final String hoy;
  final VerChequeo? alVerChequeo;
  final VoidCallback alCambiar;

  @override
  State<_HojaAveria> createState() => _HojaAveriaState();
}

class _HojaAveriaState extends State<_HojaAveria> {
  Map<String, dynamic>? _a;
  String? _error;
  bool _enviando = false;

  /// Lo que dijo el servidor del último paso: hecho (en verde) o no (en rojo). Se queda hasta el siguiente.
  String? _hecho;
  String? _fallo;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    if (_error != null) setState(() => _error = null);
    try {
      final a = await detalleDeAveria(widget.api, widget.id);
      if (mounted) setState(() => _a = a);
    } on ApiError catch (e) {
      if (mounted) setState(() => _error = e.sinRed ? '${e.avisoCorto}. Toca para reintentar.' : e.mensaje);
    }
  }

  /// Un paso (o la nota sola, con [estado] vacío): primero su nota, luego el servidor, y la hoja se pone al día ahí mismo
  /// con el paso nuevo al final del historial, como `verAveria(id)` tras guardar en la web.
  Future<void> _paso(String estado) async {
    final nota = await pedirNotaDeAveria(context, estado);
    if (nota == null || !mounted) return;
    setState(() {
      _enviando = true;
      _hecho = null;
      _fallo = null;
    });
    final String msg;
    try {
      msg = await seguirAveria(widget.api, widget.id, estado: estado, nota: nota);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _fallo = e.sinRed ? '${e.avisoCorto}: no se guardó. Inténtalo de nuevo.' : e.mensaje;
      });
      return;
    }
    widget.alCambiar();
    HapticFeedback.lightImpact();
    Map<String, dynamic>? nueva;
    try {
      nueva = await detalleDeAveria(widget.api, widget.id);
    } on ApiError {
      nueva = null;
    }
    if (!mounted) return;
    setState(() {
      if (nueva != null) _a = nueva;
      _enviando = false;
      _hecho = msg;
    });
  }

  @override
  Widget build(BuildContext context) {
    final a = _a;
    if (a == null) return CargandoFicha(error: _error, alReintentar: _cargar);
    final v = aMapa(a['vehiculo']);
    final fotos = [for (final x in (a['fotos'] is List ? a['fotos'] as List : const [])) aTexto(x)].where((x) => x.isNotEmpty).toList();
    if (fotos.isEmpty && aTexto(a['foto']).isNotEmpty) fotos.add(aTexto(a['foto']));
    final sigue = [for (final x in (a['sigue'] is List ? a['sigue'] as List : const [])) aTexto(x)];
    final por = aTexto(a['reportada_por']);
    final diario = aInt(a['diario_id']);
    final verChequeo = widget.alVerChequeo;
    return HojaControl(
      titulo: nombreYPlaca(v),
      sub: 'Reportada ${haceDias(aInt(a['dias']))}, ${aTexto(a['hora'])}${por.isEmpty ? '' : ' · $por'}',
      hijos: [
        if (fotos.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 14), child: _FotosDeAveria(fotos)),
        Text(aTexto(a['descripcion']), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: cv.tinta, height: 1.3)),
        Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 18),
          child: Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              PastillaControl(aTexto(a['estado_label']), tonoDeEstadoDeAveria(aTexto(a['estado']))),
              if (aTexto(a['urgencia_label']).isNotEmpty) PastillaControl(aTexto(a['urgencia_label']), tonoDeUrgencia(aTexto(a['urgencia']))),
            ],
          ),
        ),
        BloqueHoja(titulo: 'El seguimiento', child: _Pasos(pasos: aListaDeMapas(a['pasos']), hoy: widget.hoy)),
        if (diario > 0 && verChequeo != null)
          OutlinedButton.icon(
            key: const ValueKey('av_ver_chequeo'),
            onPressed: () => verChequeo(context, diario),
            icon: const Icon(Icons.fact_check_outlined, size: 20),
            label: const Text('Ver el chequeo donde se reportó'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(46),
              foregroundColor: cv.tinta,
              side: BorderSide(color: cv.linea, width: 1.5),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
      ],
      pie: _pie(sigue),
    );
  }

  /// Los botones del paso siguiente (`sigue`), como los de la web: en revisión y reparada arriba, la nota y descartar
  /// abajo. Sin paso siguiente (reparada o descartada), solo la nota.
  Widget _pie(List<String> sigue) {
    // El fondo de un botón lleno va con su color tal cual, también de noche: aclarado, el texto blanco no se leía.
    const azul = Color(0xFF1D4ED8), verde = Color(0xFF15803D);
    final rojo = pal.oscuro(const Color(0xFFB91C1C));
    Widget lleno(String clave, String texto, Color color) => FilledButton(
          key: ValueKey('av_paso_$clave'),
          onPressed: _enviando ? null : () => _paso(clave == 'nota' ? '' : clave),
          style: FilledButton.styleFrom(
            backgroundColor: color,
            foregroundColor: Colors.white,
            minimumSize: const Size.fromHeight(48),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          child: Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
        );
    Widget borde(String clave, String texto, Color color, {bool peligro = false}) => OutlinedButton(
          key: ValueKey('av_paso_$clave'),
          onPressed: _enviando ? null : () => _paso(clave == 'nota' ? '' : clave),
          style: OutlinedButton.styleFrom(
            foregroundColor: color,
            minimumSize: const Size.fromHeight(48),
            side: BorderSide(color: peligro ? tonoDe(TonoControl.rojo).velo : cv.linea, width: 1.5),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          child: Text(texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
        );
    final filas = <Widget>[];
    if (sigue.isNotEmpty) {
      final revision = sigue.contains('en_revision'), reparada = sigue.contains('reparada');
      if (revision && reparada) {
        filas.add(Row(children: [
          Expanded(child: lleno('en_revision', 'En revisión', azul)),
          const SizedBox(width: 8),
          Expanded(child: lleno('reparada', '✓ Reparada', verde)),
        ]));
      } else if (reparada) {
        filas.add(lleno('reparada', '✓ Reparada', verde));
      } else if (revision) {
        filas.add(lleno('en_revision', 'En revisión', azul));
      }
      filas.add(Row(children: [
        Expanded(child: borde('nota', 'Agregar nota', cv.tinta)),
        if (sigue.contains('descartada')) ...[const SizedBox(width: 8), Expanded(child: borde('descartada', 'Descartar', rojo, peligro: true))],
      ]));
    } else {
      filas.add(borde('nota', 'Agregar nota', cv.tinta));
    }
    final aviso = _enviando ? ('Guardando…', cv.gris) : (_hecho != null ? ('✓ $_hecho', cv.verde) : (_fallo != null ? (_fallo!, rojo) : null));
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (aviso != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(aviso.$1, key: const ValueKey('av_resultado'), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: aviso.$2)),
          ),
        for (final (i, f) in filas.indexed) Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 8), child: f),
      ],
    );
  }
}

/// Las fotos de una avería: una sola, grande; varias, de dos en dos. Tocar una abre el visor con todas.
class _FotosDeAveria extends StatelessWidget {
  const _FotosDeAveria(this.fotos);

  final List<String> fotos;

  void _ver(BuildContext context, int i) => verImagenes(
        context,
        [for (final u in fotos) NetworkImage(urlDelSitio(u))],
        inicial: i,
        titulo: 'Avería',
        titulos: [for (var k = 0; k < fotos.length; k++) fotos.length > 1 ? 'Avería · foto ${k + 1} de ${fotos.length}' : 'Avería'],
      );

  Widget _foto(BuildContext context, int i, {double? alto}) => Semantics(
        button: true,
        label: 'Ver la foto ${i + 1} de la avería',
        child: GestureDetector(
          key: ValueKey('av_foto_$i'),
          onTap: () => _ver(context, i),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(i == 0 && fotos.length == 1 ? 16 : 12),
            child: Container(color: const Color(0xFF0F172A), height: alto, width: double.infinity, child: FotoDeRed(urlDelSitio(fotos[i]))),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (fotos.length == 1) return _foto(context, 0, alto: 240);
    return LayoutBuilder(builder: (context, caja) {
      const espacio = 8.0;
      final ancho = (caja.maxWidth - espacio) / 2;
      return Wrap(
        spacing: espacio,
        runSpacing: espacio,
        children: [for (var i = 0; i < fotos.length; i++) SizedBox(width: ancho, height: ancho * 3 / 4, child: _foto(context, i))],
      );
    });
  }
}

/// El historial de una avería (`.av-pasos` de la web): cada paso con su punto de color, quién y cuándo, y su nota.
class _Pasos extends StatelessWidget {
  const _Pasos({required this.pasos, required this.hoy});

  final List<Map<String, dynamic>> pasos;
  final String hoy;

  Color _punto(String estado) => pal.oscuro(switch (estado) {
        'reparada' => const Color(0xFF15803D),
        'en_revision' => const Color(0xFF1D4ED8),
        'descartada' => const Color(0xFF64748B),
        'reportada' => const Color(0xFFB91C1C),
        _ => const Color(0xFF94A3B8),
      });

  @override
  Widget build(BuildContext context) {
    if (pasos.isEmpty) return Text('Sin pasos todavía.', style: TextStyle(fontSize: 13.5, color: cv.gris));
    return Column(
      children: [
        for (final (i, p) in pasos.indexed)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 18,
                  child: Column(
                    children: [
                      const SizedBox(height: 5),
                      Container(width: 10, height: 10, decoration: BoxDecoration(color: _punto(aTexto(p['estado'])), shape: BoxShape.circle)),
                      if (i < pasos.length - 1) Expanded(child: Container(width: 2, margin: const EdgeInsets.only(top: 4), color: cv.linea)),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(bottom: i < pasos.length - 1 ? 14 : 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(aTexto(p['estado_label']).isEmpty ? 'Nota' : aTexto(p['estado_label']), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: cv.tinta)),
                        Text(
                          '${aTexto(p['por']).isEmpty ? '—' : aTexto(p['por'])} · ${aTexto(p['fecha']) == hoy ? 'hoy' : fechaCorta(aTexto(p['fecha']))}, ${aTexto(p['hora'])}',
                          style: TextStyle(fontSize: 12, color: cv.gris),
                        ),
                        if (aTexto(p['nota']).isNotEmpty)
                          Container(
                            width: double.infinity,
                            margin: const EdgeInsets.only(top: 4),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                            decoration: BoxDecoration(color: cv.hueco, borderRadius: BorderRadius.circular(10)),
                            child: Text(aTexto(p['nota']), style: TextStyle(fontSize: 13.5, color: cv.suave, height: 1.35)),
                          ),
                      ],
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

/// La nota de un paso de una avería ([estado] vacío: la nota sola). Descartar y la nota sola no se envían sin su texto:
/// el botón no se enciende hasta que lo tienen (`faltaParaSeguir`). Devuelve la nota, o null si se canceló.
Future<String?> pedirNotaDeAveria(BuildContext context, String estado) => showDialog<String>(context: context, builder: (_) => _NotaDeAveria(estado: estado));

class _NotaDeAveria extends StatefulWidget {
  const _NotaDeAveria({required this.estado});

  final String estado;

  @override
  State<_NotaDeAveria> createState() => _NotaDeAveriaState();
}

class _NotaDeAveriaState extends State<_NotaDeAveria> {
  final _t = TextEditingController();

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final (titulo, etiqueta, pista, boton, color) = switch (widget.estado) {
      'en_revision' => ('Pasar a «En revisión»', 'Nota (opcional)', 'Quién la está revisando, qué falta…', 'Guardar', const Color(0xFF1D4ED8)),
      'reparada' => ('Marcar como reparada', 'Nota (opcional)', 'Qué se le hizo, quién lo reparó…', '✓ Reparada', const Color(0xFF15803D)),
      'descartada' => ('Descartar la avería', 'Por qué se descarta', 'Es lo que se lee en el historial', 'Descartar', const Color(0xFFB91C1C)),
      _ => ('Agregar una nota', 'La nota', 'Queda en el historial con tu nombre', 'Guardar', const Color(0xFF1D4ED8)),
    };
    final listo = faltaParaSeguir(widget.estado, _t.text) == null;
    return AlertDialog(
      title: Text(titulo),
      content: TextField(
        key: const ValueKey('av_nota'),
        controller: _t,
        autofocus: true,
        minLines: 2,
        maxLines: 5,
        maxLength: 1000,
        textCapitalization: TextCapitalization.sentences,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(labelText: etiqueta, hintText: pista, border: const OutlineInputBorder()),
      ),
      actions: [
        TextButton(key: const ValueKey('av_cancelar'), onPressed: () => Navigator.of(context).pop(), child: const Text('Cancelar')),
        FilledButton(
          key: const ValueKey('av_ok'),
          onPressed: listo ? () => Navigator.of(context).pop(_t.text.trim()) : null,
          style: FilledButton.styleFrom(backgroundColor: color),
          child: Text(boton),
        ),
      ],
    );
  }
}
