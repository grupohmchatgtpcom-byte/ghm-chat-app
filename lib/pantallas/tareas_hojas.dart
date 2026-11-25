import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../estado/tareas_estado.dart';
import '../modelos/fichas.dart' show urlDelSitio;
import '../modelos/tareas.dart';
import '../ui/camara.dart';
import '../ui/ficha_comun.dart' show FotoDeRed, avisoCorto;
import '../ui/tareas_comun.dart';
import 'visor_imagenes.dart';
import '../ui/elegir_hora.dart';

// Las hojas de «Tareas asignadas» (app 0.9.38): todo lo que se hace con una tarea pasa abajo, como en la web. Una hoja es
// UNA tarea y cambia de contenido (verla, marcarla hecha, pedir más tiempo, no dar el tiempo, cambiarla, cancelarla): el
// «atrás» del teléfono vuelve un paso y la ✕ la cierra. Lo mismo la de los equipos (verlos, uno, crear en dos pasos,
// editar y deshacer). Guardado, la hoja se cierra con el mensaje del servidor abajo.

/// Lo que enseña la hoja de una tarea.
enum ModoHojaTarea { ver, hecha, prorroga, rechazo, editar, cancelar }

Future<T?> _hoja<T>(BuildContext context, Widget hoja) => showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: tPapel,
      constraints: const BoxConstraints(maxWidth: 640),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (_) => hoja,
    );

/// El aviso de abajo con lo que dijo el servidor. El mensajero se toma ANTES de abrir la hoja: lo que la abrió puede ya no
/// estar al cerrarse (la prórroga respondida se va de la lista).
void avisoTarea(ScaffoldMessengerState? m, String msg, {bool mal = false}) {
  m
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg), backgroundColor: mal ? const Color(0xFF991B1B) : null));
}

/// Abre la hoja de una tarea (en [modo]: «Marcar hecha» desde la tarjeta grande, «No» desde una prórroga).
Future<void> abrirTarea(BuildContext context, TareasEstado e, int id, {ModoHojaTarea modo = ModoHojaTarea.ver}) async {
  final m = ScaffoldMessenger.maybeOf(context);
  final msg = await _hoja<String>(context, HojaTarea(e: e, id: id, modo: modo));
  if (msg != null) avisoTarea(m, msg);
}

/// Abre «Asignar tarea», con [preelegida] ya marcada.
Future<void> abrirAsignar(BuildContext context, TareasEstado e, {int preelegida = 0}) async {
  final m = ScaffoldMessenger.maybeOf(context);
  final msg = await _hoja<String>(context, HojaAsignar(e: e, preelegida: preelegida));
  if (msg != null) avisoTarea(m, msg);
}

/// «Agregar»: la gente sin tareas. Tocar a alguien abre «Asignar» con esa persona.
Future<void> abrirAgregar(BuildContext context, TareasEstado e) async {
  final r = await _hoja<int>(context, HojaAgregar(e: e));
  if (r == null || !context.mounted) return;
  if (r > 0) {
    await abrirAsignar(context, e, preelegida: r);
  } else if (e.coord != 0) {
    await abrirEquipos(context, e, inicio: PasoEquipos.miembros, coordinador: e.coord);
  }
}

/// Los pasos de la hoja de equipos.
enum PasoEquipos { lista, equipo, coordinador, miembros, deshacer }

/// La hoja de los equipos, empezando en [inicio] (la lista, crear uno, o editar el de [coordinador]).
Future<void> abrirEquipos(BuildContext context, TareasEstado e, {PasoEquipos inicio = PasoEquipos.lista, int coordinador = 0}) async {
  final m = ScaffoldMessenger.maybeOf(context);
  final msg = await _hoja<String>(context, HojaEquipos(e: e, inicio: inicio, coordinador: coordinador));
  if (msg != null) avisoTarea(m, msg);
}

/// El marco de una hoja: el título con su ✕ (que la cierra del todo), lo de dentro, que se desplaza, y el pie fijo.
/// Es `HojaCz` de Cashea con los colores de esta pantalla y una ✕ que no se queda en un paso intermedio.
class _Marco extends StatelessWidget {
  const _Marco({required this.titulo, required this.hijos, this.pie, this.scroll});

  final String titulo;
  final List<Widget> hijos;
  final Widget? pie;
  final ScrollController? scroll;

  @override
  Widget build(BuildContext context) {
    final abajo = MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.92),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 10, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(titulo, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: -0.35, height: 1.25, color: tTinta)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    key: const ValueKey('t_hoja_cerrar'),
                    tooltip: 'Cerrar',
                    onPressed: () => Navigator.of(context).pop(),
                    style: IconButton.styleFrom(backgroundColor: tSuelo, foregroundColor: tTinta),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                controller: scroll,
                padding: EdgeInsets.fromLTRB(16, 2, 16, pie == null ? 18 + abajo : 14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: hijos),
              ),
            ),
            if (pie != null)
              Container(
                padding: EdgeInsets.fromLTRB(16, 10, 16, 12 + abajo),
                decoration: BoxDecoration(color: tPapel, border: Border(top: BorderSide(color: tLinea))),
                child: pie,
              ),
          ],
        ),
      ),
    );
  }
}

/// El texto de un bloque gris (`.d-txt`), que respeta los saltos de línea.
class _Texto extends StatelessWidget {
  const _Texto(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(color: tHueco, borderRadius: BorderRadius.circular(16)),
      child: Text(texto, style: TextStyle(fontSize: 15, height: 1.45, color: tTinta2)),
    );
  }
}

const _g = SizedBox(height: 14);

// ── La hoja de una tarea ──

class HojaTarea extends StatefulWidget {
  const HojaTarea({super.key, required this.e, required this.id, this.modo = ModoHojaTarea.ver});

  final TareasEstado e;
  final int id;
  final ModoHojaTarea modo;

  @override
  State<HojaTarea> createState() => _HojaTareaState();
}

class _HojaTareaState extends State<HojaTarea> {
  late final List<ModoHojaTarea> _pila = [];
  final _nota = TextEditingController();
  final _motivo = TextEditingController();
  final _respuesta = TextEditingController();
  final _titulo = TextEditingController();
  final _detalle = TextEditingController();
  final List<File> _fotos = [];
  DateTime? _vence;
  int? _atajo;
  bool _enviando = false;
  double? _progreso;
  String? _error;

  TareasEstado get _e => widget.e;
  ModoHojaTarea get _modo => _pila.last;

  @override
  void initState() {
    super.initState();
    _e.addListener(_alCambiar);
    _ir(widget.modo, repintar: false);
  }

  @override
  void dispose() {
    _e.removeListener(_alCambiar);
    for (final c in [_nota, _motivo, _respuesta, _titulo, _detalle]) {
      c.dispose();
    }
    super.dispose();
  }

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  /// Otro paso: cada formulario empieza limpio (el de cambiar, con lo que tiene la tarea).
  void _ir(ModoHojaTarea m, {bool repintar = true}) {
    final t = _e.datos?.porId(widget.id);
    _error = null;
    if (m == ModoHojaTarea.ver) {
      _pila
        ..clear()
        ..add(m);
    } else {
      _pila.add(m);
    }
    if (m == ModoHojaTarea.prorroga) {
      _vence = null;
      _atajo = null;
      _motivo.clear();
    } else if (m == ModoHojaTarea.editar && t != null) {
      _titulo.text = t.titulo;
      _detalle.text = t.detalle;
      _vence = t.venceEn == null ? null : _e.zona.pared(t.venceEn!);
      _atajo = null;
    } else if (m == ModoHojaTarea.cancelar) {
      _motivo.clear();
    } else if (m == ModoHojaTarea.rechazo) {
      _respuesta.clear();
    }
    if (repintar) setState(() {});
  }

  void _atras() {
    if (_pila.length > 1) setState(() => _pila.removeLast());
  }

  Future<void> _mandar(Future<ResultadoTarea> Function() mandar) async {
    if (_enviando) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _enviando = true;
      _error = null;
      _progreso = null;
    });
    final r = await mandar();
    if (!mounted) return;
    if (r.ok) {
      Navigator.of(context).pop(r.msg);
      return;
    }
    setState(() {
      _enviando = false;
      _error = r.msg;
    });
  }

  Future<void> _ponerFoto() async {
    final max = _e.datos?.limites.maxFotos ?? 3;
    final libres = max - _fotos.length;
    if (libres <= 0) return;
    final origen = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      backgroundColor: tPapel,
      builder: (hoja) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(leading: const Icon(Icons.photo_camera_outlined), title: const Text('Tomar foto'), onTap: () => Navigator.of(hoja).pop(ImageSource.camera)),
            ListTile(leading: const Icon(Icons.photo_library_outlined), title: const Text('Elegir de la galería'), onTap: () => Navigator.of(hoja).pop(ImageSource.gallery)),
          ],
        ),
      ),
    );
    if (origen == null || !mounted) return;
    try {
      // Achicadas en el teléfono antes de subir (1600 px, JPEG 82 %), como la web: una de 8 MB llega en unos 300 KB.
      final List<XFile> xs;
      if (origen == ImageSource.camera) {
        final x = await tomarFotoEnLaApp(context, lado: 1600, calidad: 82);
        xs = x == null ? const [] : [x];
      } else if (libres == 1) {
        final x = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, maxHeight: 1600, imageQuality: 82);
        xs = x == null ? const [] : [x];
      } else {
        xs = await ImagePicker().pickMultiImage(maxWidth: 1600, maxHeight: 1600, imageQuality: 82, limit: libres);
      }
      if (!mounted || xs.isEmpty) return;
      setState(() {
        _fotos.addAll(xs.take(libres).map((x) => File(x.path)));
        _error = null;
      });
    } on PlatformException {
      if (mounted) avisoCorto(context, 'No se pudo abrir la cámara o la galería.', mal: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _e.datos;
    final t = d?.porId(widget.id);
    if (d == null || t == null) {
      return const _Marco(titulo: 'Tarea', hijos: [_Texto('Esta tarea ya no está: la lista se puso al día.')]);
    }
    final (titulo, hijos, pie) = switch (_modo) {
      ModoHojaTarea.ver => (t.titulo, _ver(d, t), null),
      ModoHojaTarea.hecha => ('Marcar hecha', _formHecha(d, t), _pieHecha(t)),
      ModoHojaTarea.prorroga => ('Pedir más tiempo', _formProrroga(t), _pie('Pedir más tiempo', Icons.hourglass_top_rounded, () => _mandar(() => _e.pedirProrroga(t.id, hasta: _vence, motivo: _motivo.text)))),
      ModoHojaTarea.rechazo => ('No dar más tiempo', _formRechazo(t), t.prorroga == null ? null : _pie('No dar más tiempo', null, () => _mandar(() => _e.resolverProrroga(t.prorroga!.id, acepta: false, respuesta: _respuesta.text)))),
      ModoHojaTarea.editar => ('Cambiar la tarea', _formEditar(t), _pie('Guardar los cambios', null, () => _mandar(() => _e.editar(t.id, titulo: _titulo.text, detalle: _detalle.text, vence: _vence)))),
      ModoHojaTarea.cancelar => ('Cancelar la tarea', _formCancelar(t), _pie('Cancelar la tarea', null, () => _mandar(() => _e.cancelar(t.id, motivo: _motivo.text)), peligro: true)),
    };
    return PopScope(
      canPop: _pila.length <= 1,
      onPopInvokedWithResult: (hecho, _) {
        if (!hecho) _atras();
      },
      child: _Marco(titulo: titulo, hijos: hijos, pie: pie),
    );
  }

  Widget _pie(String texto, IconData? icono, VoidCallback alTocar, {bool peligro = false}) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_error != null) ...[ErrorTarea(_error!), const SizedBox(height: 10)],
        BotonTarea(
          key: const ValueKey('t_hoja_enviar'),
          texto: _enviando ? 'Guardando…' : texto,
          icono: icono,
          estilo: peligro ? EstiloBoton.peligro : EstiloBoton.principal,
          cargando: _enviando,
          alTocar: alTocar,
        ),
      ],
    );
  }

  Widget _volver() => Align(
        alignment: Alignment.centerLeft,
        child: EnlaceTarea(key: const ValueKey('t_volver'), texto: 'Volver a la tarea', icono: Icons.chevron_left_rounded, alTocar: _enviando ? null : () => _ir(ModoHojaTarea.ver)),
      );

  // ── Ver ──

  List<Widget> _ver(DatosTareas d, TareaAsignada t) {
    final ahora = _e.ahora;
    final u = urgenciaDe(t, ahora);
    final tono = tonoDeUrgencia(u);
    final soyYo = d.esMia(t);
    final p = t.prorroga;
    return [
      Align(alignment: Alignment.centerLeft, child: PastillaUrgencia(u)),
      if (t.pendiente) ...[
        _g,
        Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [tono.velo, Color.lerp(tono.velo, tPapel, 0.75)!]),
          ),
          child: RelojTarea(t: t, ahora: ahora, mia: soyYo, numero: 38),
        ),
      ],
      if (t.detalle.isNotEmpty) ...[_g, _Texto(t.detalle)],
      _g,
      _Datos(filas: [
        ('Para', CaraTarea(t.para, lado: 28), t.para.nombre),
        ('La asignó', CaraTarea(t.de, lado: 28), t.de.nombre),
        ('Vence', null, t.venceTexto),
        ('Asignada', null, t.asignadaEn == null ? '' : _e.zona.cuando(t.asignadaEn!, ahora)),
      ]),
      if (p != null) ...[
        _g,
        _CajaAmbar(
          titulo: soyYo ? 'Pediste más tiempo' : '${t.para.primerNombre} pide más tiempo',
          linea: 'Hasta ${p.vencePedidoTexto} · lo pidió ${p.pedidaTexto}',
          motivo: p.motivo,
          pie: soyYo ? 'Esperando la respuesta de ${t.de.primerNombre}.' : null,
        ),
        if (t.puede.resolver) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: BotonTarea(
                  key: ValueKey('t_dar_${p.id}'),
                  texto: 'Dar el tiempo',
                  icono: Icons.check_rounded,
                  cargando: _enviando,
                  alTocar: () => _mandar(() => _e.resolverProrroga(p.id, acepta: true)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: BotonTarea(key: ValueKey('t_no_${t.id}'), texto: 'No dar', estilo: EstiloBoton.claro, alTocar: _enviando ? null : () => _ir(ModoHojaTarea.rechazo)),
              ),
            ],
          ),
          if (_error != null) ...[const SizedBox(height: 10), ErrorTarea(_error!)],
        ],
      ],
      if (t.estado == 'hecha') ...[
        _g,
        _CajaCerrada(
          icono: Icons.check_rounded,
          titulo: 'Hecha ${t.hechaTexto}${u == urgHechaTarde ? ' · tarde' : ''}',
          texto: t.hechaNota,
          fotos: t.fotos,
          tituloFotos: t.titulo,
        ),
      ],
      if (t.estado == 'cancelada') ...[
        _g,
        _CajaCerrada(icono: Icons.close_rounded, titulo: 'Cancelada ${t.canceladaTexto}', texto: t.motivoCancelacion),
      ],
      if (t.prorrogas.isNotEmpty) ...[
        _g,
        Text('Más tiempo pedido', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: tTinta2)),
        const SizedBox(height: 4),
        for (var i = 0; i < t.prorrogas.length; i++) _Historial(p: t.prorrogas[i], primero: i == 0),
      ],
      if (t.puede.hecha || t.puede.prorroga || t.puede.editar || t.puede.cancelar) _g,
      if (t.puede.hecha) ...[
        BotonTarea(key: const ValueKey('t_ir_hecha'), texto: 'Marcar hecha', icono: Icons.check_rounded, alTocar: () => _ir(ModoHojaTarea.hecha)),
        const SizedBox(height: 10),
      ],
      if (t.puede.prorroga) ...[
        BotonTarea(key: const ValueKey('t_ir_prorroga'), texto: 'Pedir más tiempo', icono: Icons.hourglass_top_rounded, estilo: EstiloBoton.claro, alTocar: () => _ir(ModoHojaTarea.prorroga)),
        const SizedBox(height: 10),
      ],
      if (t.puede.editar) ...[
        BotonTarea(key: const ValueKey('t_ir_editar'), texto: 'Cambiar la tarea', icono: Icons.edit_outlined, estilo: EstiloBoton.claro, alTocar: () => _ir(ModoHojaTarea.editar)),
        const SizedBox(height: 4),
      ],
      if (t.puede.cancelar)
        Align(
          alignment: Alignment.centerLeft,
          child: EnlaceTarea(key: const ValueKey('t_ir_cancelar'), texto: 'Cancelar la tarea', rojo: true, alTocar: () => _ir(ModoHojaTarea.cancelar)),
        ),
    ];
  }

  // ── Marcar hecha ──

  List<Widget> _formHecha(DatosTareas d, TareaAsignada t) {
    final max = d.limites.maxFotos;
    return [
      _volver(),
      const RotuloTarea('¿Cómo quedó?'),
      TextField(
        key: const ValueKey('t_nota'),
        controller: _nota,
        maxLength: 2000,
        minLines: 3,
        maxLines: 8,
        textCapitalization: TextCapitalization.sentences,
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        style: TextStyle(fontSize: 16, height: 1.45, color: tTinta),
        decoration: campoTarea(pista: 'Cuenta lo que hiciste'),
      ),
      const SizedBox(height: 16),
      RotuloTarea('Fotos de cómo quedó', extra: 'hasta $max'),
      LayoutBuilder(
        builder: (context, caja) {
          final lado = (caja.maxWidth - 16) / 3;
          return Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < _fotos.length; i++)
                SizedBox(
                  width: lado,
                  height: lado,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      GestureDetector(
                        onTap: () => verImagenes(context, [for (final f in _fotos) FileImage(f)], inicial: i, titulo: 'Fotos de cómo quedó'),
                        child: ClipRRect(borderRadius: BorderRadius.circular(14), child: Image.file(_fotos[i], fit: BoxFit.cover, cacheWidth: 400)),
                      ),
                      Positioned(
                        top: 2,
                        right: 2,
                        child: IconButton(
                          tooltip: 'Quitar la foto ${i + 1}',
                          onPressed: _enviando ? null : () => setState(() => _fotos.removeAt(i)),
                          style: IconButton.styleFrom(backgroundColor: const Color(0xB80F172A), foregroundColor: Colors.white, minimumSize: const Size(32, 32), padding: EdgeInsets.zero),
                          icon: const Icon(Icons.close_rounded, size: 16),
                        ),
                      ),
                    ],
                  ),
                ),
              if (_fotos.length < max)
                SizedBox(
                  width: lado,
                  height: lado,
                  child: Material(
                    color: tHueco,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: tLinea2, width: 1.5)),
                    child: InkWell(
                      key: const ValueKey('t_poner_foto'),
                      customBorder: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      onTap: _enviando ? null : _ponerFoto,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.photo_camera_outlined, size: 26, color: tTinta2),
                          const SizedBox(height: 6),
                          Text('Agregar foto', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: tTinta2)),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    ];
  }

  Widget _pieHecha(TareaAsignada t) {
    final p = _progreso;
    final subiendo = _enviando && _fotos.isNotEmpty;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_error != null) ...[ErrorTarea(_error!), const SizedBox(height: 10)],
        BotonTarea(
          key: const ValueKey('t_hoja_enviar'),
          texto: subiendo ? 'Subiendo las fotos…${p == null ? '' : ' ${(p * 100).round()} %'}' : (_enviando ? 'Guardando…' : 'Marcar hecha'),
          icono: Icons.check_rounded,
          cargando: _enviando,
          alTocar: () => _mandar(() => _e.marcarHecha(
                t.id,
                nota: _nota.text,
                fotos: List.of(_fotos),
                alProgreso: (v) {
                  if (mounted) setState(() => _progreso = v);
                },
              )),
        ),
        const SizedBox(height: 6),
        Text('Hace falta la nota, una foto o las dos.', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: tGris)),
      ],
    );
  }

  // ── Pedir más tiempo ──

  List<Widget> _formProrroga(TareaAsignada t) => [
        _volver(),
        CampoHora(
          e: _e,
          titulo: '¿Hasta cuándo?',
          base: t.venceEn,
          valor: _vence,
          atajo: _atajo,
          alCambiar: (v, a) => setState(() {
            _vence = v;
            _atajo = a;
            _error = null;
          }),
        ),
        const SizedBox(height: 16),
        const RotuloTarea('¿Por qué necesitas más tiempo?'),
        TextField(
          key: const ValueKey('t_motivo'),
          controller: _motivo,
          maxLength: 1000,
          minLines: 3,
          maxLines: 6,
          textCapitalization: TextCapitalization.sentences,
          style: TextStyle(fontSize: 16, height: 1.45, color: tTinta),
          decoration: campoTarea(pista: 'Por ejemplo: falta el repuesto'),
        ),
      ];

  // ── No dar el tiempo ──

  List<Widget> _formRechazo(TareaAsignada t) {
    final p = t.prorroga;
    if (p == null) return [_volver(), const _Texto('Esa prórroga ya se respondió.')];
    return [
      _volver(),
      _CajaAmbar(titulo: '${t.para.primerNombre} pide hasta ${p.vencePedidoTexto}', motivo: p.motivo),
      const SizedBox(height: 16),
      const RotuloTarea('¿Por qué no?'),
      TextField(
        key: const ValueKey('t_respuesta'),
        controller: _respuesta,
        autofocus: true,
        maxLength: 1000,
        minLines: 3,
        maxLines: 6,
        textCapitalization: TextCapitalization.sentences,
        style: TextStyle(fontSize: 16, height: 1.45, color: tTinta),
        decoration: campoTarea(pista: 'Se lo decimos en el chat'),
      ),
    ];
  }

  // ── Cambiar ──

  List<Widget> _formEditar(TareaAsignada t) => [
        _volver(),
        const RotuloTarea('¿Qué hay que hacer?'),
        TextField(
          key: const ValueKey('t_titulo'),
          controller: _titulo,
          maxLength: 160,
          textCapitalization: TextCapitalization.sentences,
          style: TextStyle(fontSize: 16, color: tTinta),
          decoration: campoTarea(),
        ),
        const SizedBox(height: 16),
        const RotuloTarea('Detalle', extra: 'opcional'),
        TextField(
          key: const ValueKey('t_detalle'),
          controller: _detalle,
          maxLength: 5000,
          minLines: 3,
          maxLines: 8,
          textCapitalization: TextCapitalization.sentences,
          style: TextStyle(fontSize: 16, height: 1.45, color: tTinta),
          decoration: campoTarea(),
        ),
        const SizedBox(height: 16),
        CampoHora(
          e: _e,
          titulo: '¿Para cuándo?',
          valor: _vence,
          atajo: _atajo,
          alCambiar: (v, a) => setState(() {
            _vence = v;
            _atajo = a;
            _error = null;
          }),
        ),
      ];

  // ── Cancelar ──

  List<Widget> _formCancelar(TareaAsignada t) => [
        _volver(),
        _Texto('A ${t.para.primerNombre} le llega al chat que ya no tiene que hacerla.'),
        const SizedBox(height: 16),
        const RotuloTarea('Motivo', extra: 'opcional'),
        TextField(
          key: const ValueKey('t_motivo'),
          controller: _motivo,
          maxLength: 500,
          minLines: 2,
          maxLines: 5,
          textCapitalization: TextCapitalization.sentences,
          style: TextStyle(fontSize: 16, height: 1.45, color: tTinta),
          decoration: campoTarea(),
        ),
      ];
}

/// Los datos de la tarea (`.datos`): la etiqueta a la izquierda y el valor, con su cara si es una persona.
class _Datos extends StatelessWidget {
  const _Datos({required this.filas});

  final List<(String, Widget?, String)> filas;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: tLinea)),
      child: Column(
        children: [
          for (var i = 0; i < filas.length; i++)
            MergeSemantics(
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(border: i == 0 ? null : Border(top: BorderSide(color: tLinea))),
                child: Row(
                  children: [
                    SizedBox(width: 82, child: Text(filas[i].$1, style: TextStyle(fontSize: 13.5, color: tGris))),
                    const SizedBox(width: 12),
                    if (filas[i].$2 != null) ...[filas[i].$2!, const SizedBox(width: 8)],
                    Expanded(child: Text(filas[i].$3, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, height: 1.3, color: tTinta, fontFeatures: tTabular))),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// La prórroga en su caja ámbar: quién pide, hasta cuándo y su motivo.
class _CajaAmbar extends StatelessWidget {
  const _CajaAmbar({required this.titulo, this.linea, required this.motivo, this.pie});

  final String titulo;
  final String? linea;
  final String motivo;
  final String? pie;

  @override
  Widget build(BuildContext context) {
    final letra = tAmbarTexto;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(color: tAmbarVelo, borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(titulo, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, height: 1.3, color: letra)),
          if (linea != null) Text(linea!, style: TextStyle(fontSize: 14, height: 1.35, color: letra, fontFeatures: tTabular)),
          if (motivo.isNotEmpty) ...[const SizedBox(height: 6), Text('«$motivo»', style: TextStyle(fontSize: 14, height: 1.4, color: letra))],
          if (pie != null) ...[const SizedBox(height: 6), Text(pie!, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: letra))],
        ],
      ),
    );
  }
}

/// La prueba de lo hecho (la nota y las fotos), o el motivo de la cancelación.
class _CajaCerrada extends StatelessWidget {
  const _CajaCerrada({required this.icono, required this.titulo, required this.texto, this.fotos = const [], this.tituloFotos = ''});

  final IconData icono;
  final String titulo;
  final String texto;
  final List<String> fotos;
  final String tituloFotos;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(color: tHueco, borderRadius: BorderRadius.circular(16), border: Border.all(color: tLinea)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(icono, size: 18, color: tTinta),
              const SizedBox(width: 6),
              Expanded(child: Text(titulo, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: tTinta))),
            ],
          ),
          if (texto.isNotEmpty) ...[const SizedBox(height: 6), Text(texto, style: TextStyle(fontSize: 14, height: 1.45, color: tTinta2))],
          if (fotos.isNotEmpty) ...[
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, caja) {
                final lado = (caja.maxWidth - 16) / 3;
                final urls = [for (final f in fotos) urlDelSitio(f)];
                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 0; i < urls.length; i++)
                      Semantics(
                        button: true,
                        label: 'Foto ${i + 1}',
                        child: GestureDetector(
                          onTap: () => verImagenes(context, [for (final u in urls) NetworkImage(u)], inicial: i, titulo: tituloFotos),
                          child: ClipRRect(borderRadius: BorderRadius.circular(14), child: FotoDeRed(urls[i], alto: lado, ancho: lado)),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

/// Una prórroga ya resuelta: se dio, no se dio o quedó sin efecto, y lo que se dijo.
class _Historial extends StatelessWidget {
  const _Historial({required this.p, required this.primero});

  final ProrrogaTarea p;
  final bool primero;

  @override
  Widget build(BuildContext context) {
    final punto = switch (p.estado) {
      'aceptada' => tVerde,
      'rechazada' => tRojo,
      _ => tLinea2,
    };
    return MergeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(border: primero ? null : Border(top: BorderSide(color: tLinea))),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(margin: const EdgeInsets.only(top: 6), width: 8, height: 8, decoration: BoxDecoration(color: punto, shape: BoxShape.circle)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(p.queFue, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: tTinta)),
                  Text(
                    'Pedido ${p.pedidaTexto}: «${p.motivo}»${p.respuesta.isNotEmpty ? ' · Respuesta: «${p.respuesta}»' : ''}',
                    style: TextStyle(fontSize: 13.5, height: 1.4, color: tGris),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// La hora límite: los atajos, la fecha y la hora a mano, y debajo «Vence … · en …». [valor] es la hora de Caracas; la
/// guarda quien la usa, que recibe cada cambio con el atajo tocado (null si se eligió a mano).
class CampoHora extends StatelessWidget {
  const CampoHora({super.key, required this.e, required this.titulo, required this.valor, required this.atajo, required this.alCambiar, this.base});

  final TareasEstado e;
  final String titulo;

  /// La hora que ya tiene la tarea (pedir más tiempo): los atajos salen desde ella.
  final DateTime? base;
  final DateTime? valor;
  final int? atajo;
  final void Function(DateTime pared, int? atajo) alCambiar;

  Future<void> _elegir(BuildContext context) async {
    FocusScope.of(context).unfocus();
    final hoy = e.zona.pared(e.ahora);
    final primero = DateTime(hoy.year, hoy.month, hoy.day);
    final ultimo = primero.add(Duration(days: e.datos?.limites.diasMaximos ?? 180));
    final actual = valor ?? (base == null ? null : e.zona.pared(base!));
    var inicial = actual == null ? primero : DateTime(actual.year, actual.month, actual.day);
    if (inicial.isBefore(primero)) inicial = primero;
    if (inicial.isAfter(ultimo)) inicial = ultimo;
    final dia = await showDatePicker(context: context, initialDate: inicial, firstDate: primero, lastDate: ultimo, helpText: 'Fecha límite');
    if (dia == null || !context.mounted) return;
    final hora = await elegirHora(
      context,
      inicial: actual == null ? const TimeOfDay(hour: 17, minute: 0) : TimeOfDay(hour: actual.hour, minute: actual.minute),
      titulo: 'Hora límite',
    );
    if (hora == null) return;
    alCambiar(DateTime.utc(dia.year, dia.month, dia.day, hora.hour, hora.minute), null);
  }

  @override
  Widget build(BuildContext context) {
    final ahora = e.ahora;
    final atajos = atajosDeHora(ahora, e.zona, base: base);
    final v = valor;
    InlineSpan previa;
    if (v == null) {
      previa = const TextSpan(text: 'Elige la fecha y la hora.');
    } else {
      final instante = e.zona.instante(v);
      final falta = instante.difference(ahora);
      previa = falta <= Duration.zero
          ? TextSpan(text: 'Esa hora ya pasó.', style: TextStyle(fontWeight: FontWeight.w700, color: tRojo))
          : TextSpan(children: [
              const TextSpan(text: 'Vence '),
              TextSpan(text: e.zona.cuando(instante, ahora), style: TextStyle(fontWeight: FontWeight.w700, color: tTinta)),
              TextSpan(text: ' · en ${duracionTexto(falta)}'),
            ]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RotuloTarea(titulo),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var i = 0; i < atajos.length; i++)
              ChipTarea(key: ValueKey('t_atajo_$i'), texto: atajos[i].texto, elegido: atajo == i, alTocar: () => alCambiar(atajos[i].pared, i)),
          ],
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          key: const ValueKey('t_fecha'),
          onPressed: () => _elegir(context),
          icon: Icon(Icons.event_rounded, size: 20, color: tTinta2),
          label: Text(
            v == null ? 'Elegir fecha y hora' : e.zona.cuando(e.zona.instante(v), ahora),
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: v == null ? tGris : tTinta, fontFeatures: tTabular),
          ),
          style: OutlinedButton.styleFrom(
            alignment: Alignment.centerLeft,
            minimumSize: const Size.fromHeight(48),
            backgroundColor: tHueco,
            side: BorderSide(color: tLinea2, width: 1.5),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
        const SizedBox(height: 8),
        Semantics(
          liveRegion: true,
          child: Text.rich(previa, key: const ValueKey('t_previa'), style: TextStyle(fontSize: 13.5, height: 1.35, color: tGris, fontFeatures: tTabular)),
        ),
      ],
    );
  }
}

// ── Asignar ──

class HojaAsignar extends StatefulWidget {
  const HojaAsignar({super.key, required this.e, this.preelegida = 0});

  final TareasEstado e;
  final int preelegida;

  @override
  State<HojaAsignar> createState() => _HojaAsignarState();
}

class _HojaAsignarState extends State<HojaAsignar> {
  final _para = <int>[];
  final _titulo = TextEditingController();
  final _detalle = TextEditingController();
  final _scroll = ScrollController();
  int _paso = 1;
  String _busca = '';
  DateTime? _vence;
  int? _atajo;
  bool _enviando = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.preelegida > 0) _para.add(widget.preelegida);
    widget.e.addListener(_alCambiar);
  }

  @override
  void dispose() {
    widget.e.removeListener(_alCambiar);
    _titulo.dispose();
    _detalle.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  void _subirAlInicio() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
    });
  }

  void _tocar(int id) => setState(() {
        if (!_para.remove(id)) _para.add(id);
        _error = null;
      });

  void _irAPaso2() {
    if (_para.isEmpty) {
      setState(() => _error = 'Elige a quién se la asignas.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _paso = 2;
      _busca = '';
      _error = null;
    });
    _subirAlInicio();
  }

  void _volverAPaso1() {
    FocusScope.of(context).unfocus();
    setState(() {
      _paso = 1;
      _busca = '';
      _error = null;
    });
    _subirAlInicio();
  }

  String _resumenPara(List<PersonaTarea> elegidas) {
    if (elegidas.isEmpty) return '';
    if (elegidas.length == 1) return elegidas.first.nombre;
    final primeros = [for (final p in elegidas.take(2)) p.primerNombre].join(', ');
    final resto = elegidas.length - 2;
    return resto > 0 ? '$primeros y $resto más' : primeros;
  }

  Future<void> _asignar() async {
    if (_enviando) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _enviando = true;
      _error = null;
    });
    final r = await widget.e.asignar(para: List.of(_para), titulo: _titulo.text, detalle: _detalle.text, vence: _vence);
    if (!mounted) return;
    if (r.ok) {
      Navigator.of(context).pop(r.msg);
      return;
    }
    setState(() {
      _enviando = false;
      _error = r.msg;
    });
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.e.datos;
    final gente = [...?d?.equipo]..sort((a, b) => compararNombres(a.nombre, b.nombre));
    final visibles = [for (final p in gente) if (_para.contains(p.id) || nombreCoincide(p.nombre, _busca)) p];
    final n = _para.length;
    final elegidas = [
      for (final id in _para)
        if (gente.where((p) => p.id == id).firstOrNull case final p?) p,
    ];
    final List<Widget> hijos;
    final Widget pie;

    if (_paso == 1) {
      hijos = [
        Text('Paso 1 de 2 · Selecciona a los colaboradores', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: tGris)),
        const SizedBox(height: 6),
        RotuloTarea('¿Para quién?', extra: n == 0 ? '' : '$n ${n == 1 ? 'elegida' : 'elegidas'}'),
        if (gente.length > 12) ...[BuscadorTarea(llave: const ValueKey('t_buscar_para'), alCambiar: (q) => setState(() => _busca = q)), const SizedBox(height: 10)],
        if (gente.isEmpty)
          const _Texto('No tienes a quién asignarle tareas: tu equipo está vacío.')
        else
          LayoutBuilder(
            builder: (context, caja) {
              final ancho = (caja.maxWidth - 12) / 4;
              return Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [for (final p in visibles) SizedBox(width: ancho, child: _Quien(p: p, elegido: _para.contains(p.id), alTocar: () => _tocar(p.id)))],
              );
            },
          ),
      ];
      pie = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error != null) ...[ErrorTarea(_error!), const SizedBox(height: 10)],
          BotonTarea(
            key: const ValueKey('t_asignar_siguiente'),
            texto: n == 0 ? 'Siguiente' : 'Siguiente ($n)',
            icono: Icons.arrow_forward_rounded,
            alTocar: gente.isEmpty ? null : _irAPaso2,
          ),
        ],
      );
    } else {
      hijos = [
        Align(
          alignment: Alignment.centerLeft,
          child: EnlaceTarea(
            key: const ValueKey('t_asignar_atras'),
            texto: 'Cambiar colaboradores',
            icono: Icons.chevron_left_rounded,
            alTocar: _enviando ? null : _volverAPaso1,
          ),
        ),
        const SizedBox(height: 4),
        Material(
          color: tAzulVelo,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: _enviando ? null : _volverAPaso1,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  CaritasTarea(elegidas),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Paso 2 de 2 · Para $n ${n == 1 ? 'colaborador' : 'colaboradores'}',
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: tGris),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _resumenPara(elegidas),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: tTinta),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        const RotuloTarea('¿Qué hay que hacer?'),
        TextField(
          key: const ValueKey('t_titulo'),
          controller: _titulo,
          maxLength: 160,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
          style: TextStyle(fontSize: 16, color: tTinta),
          decoration: campoTarea(pista: 'Por ejemplo: ordenar la vitrina de filtros'),
        ),
        const SizedBox(height: 16),
        const RotuloTarea('Detalle', extra: 'opcional'),
        TextField(
          key: const ValueKey('t_detalle'),
          controller: _detalle,
          maxLength: 5000,
          minLines: 2,
          maxLines: 6,
          textCapitalization: TextCapitalization.sentences,
          style: TextStyle(fontSize: 16, height: 1.45, color: tTinta),
          decoration: campoTarea(pista: 'Lo que necesita saber para hacerla bien'),
        ),
        const SizedBox(height: 16),
        CampoHora(
          e: widget.e,
          titulo: '¿Para cuándo?',
          valor: _vence,
          atajo: _atajo,
          alCambiar: (v, a) => setState(() {
            _vence = v;
            _atajo = a;
            _error = null;
          }),
        ),
      ];
      pie = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error != null) ...[ErrorTarea(_error!), const SizedBox(height: 10)],
          BotonTarea(
            key: const ValueKey('t_hoja_enviar'),
            texto: _enviando ? 'Asignando…' : (n > 1 ? 'Asignar a $n' : 'Asignar'),
            icono: Icons.add_rounded,
            cargando: _enviando,
            alTocar: _asignar,
          ),
        ],
      );
    }

    return PopScope(
      canPop: !_enviando && _paso == 1,
      onPopInvokedWithResult: (hecho, _) {
        if (!hecho && !_enviando && _paso == 2) _volverAPaso1();
      },
      child: _Marco(
        titulo: 'Asignar tarea',
        scroll: _scroll,
        hijos: hijos,
        pie: pie,
      ),
    );
  }
}

/// Una cara para elegir: el círculo grande, su ✓ si está elegida y el primer nombre.
class _Quien extends StatelessWidget {
  const _Quien({required this.p, required this.elegido, required this.alTocar});

  final PersonaTarea p;
  final bool elegido;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: elegido,
      label: p.nombre,
      excludeSemantics: true,
      child: Material(
        color: elegido ? tAzulVelo : Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          key: ValueKey('t_para_${p.id}'),
          borderRadius: BorderRadius.circular(18),
          onTap: alTocar,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(2, 8, 2, 6),
            child: Column(
              children: [
                SizedBox(
                  width: 62,
                  height: 62,
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.center,
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        width: 62,
                        height: 62,
                        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: elegido ? tBoton : Colors.transparent, width: 2.5)),
                      ),
                      CaraTarea(p, lado: 52),
                      if (elegido)
                        Positioned(
                          top: -2,
                          right: -2,
                          child: Container(
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(color: tBoton, shape: BoxShape.circle, border: Border.all(color: tPapel, width: 2)),
                            child: Icon(Icons.check_rounded, size: 13, color: tSobreBoton),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Text(p.primerNombre, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: tTinta2)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Agregar ──

class HojaAgregar extends StatefulWidget {
  const HojaAgregar({super.key, required this.e});

  final TareasEstado e;

  @override
  State<HojaAgregar> createState() => _HojaAgregarState();
}

class _HojaAgregarState extends State<HojaAgregar> {
  String _busca = '';

  @override
  Widget build(BuildContext context) {
    final e = widget.e;
    final d = e.datos;
    if (d == null) return const _Marco(titulo: 'Agregar', hijos: []);
    final sel = d.equipoDe(e.coord);
    final resto = restoDelEquipo(d, e.coord);
    final visibles = [for (final id in resto) if (nombreCoincide(d.persona(id).nombre, _busca)) id];
    final explicacion = sel != null
        ? 'La gente del equipo de ${d.persona(sel.coordinador).nombre} que todavía no tiene tareas.'
        : (d.esAdmin ? 'La gente que todavía no tiene tareas.' : 'La gente de tu equipo que todavía no tiene tareas.');
    return _Marco(
      titulo: 'Agregar',
      hijos: [
        Text('$explicacion Toca a alguien para asignarle una.', style: TextStyle(fontSize: 13.5, height: 1.4, color: tGris)),
        const SizedBox(height: 12),
        if (resto.length > 8) ...[BuscadorTarea(alCambiar: (q) => setState(() => _busca = q)), const SizedBox(height: 10)],
        if (resto.isEmpty)
          VacioTareas(
            titulo: 'Todos ya tienen tareas',
            texto: d.gestionaEquipos ? 'Para sumar gente, edita el equipo.' : 'Para sumar gente a tu equipo, pídeselo a un Admin.',
            icono: Icons.groups_rounded,
            azul: true,
          )
        else
          CajaLista(
            plana: true,
            sangria: 68,
            filas: [
              for (final id in visibles)
                FilaPersonaTarea(
                  llave: ValueKey('t_agregar_$id'),
                  p: d.persona(id),
                  derecha: Container(width: 32, height: 32, decoration: BoxDecoration(color: tAzulVelo, shape: BoxShape.circle), child: Icon(Icons.add_rounded, size: 18, color: tAzul)),
                  alTocar: () => Navigator.of(context).pop(id),
                ),
            ],
          ),
        if (d.gestionaEquipos && sel != null) ...[
          const SizedBox(height: 14),
          BotonTarea(texto: 'Editar el equipo', icono: Icons.edit_outlined, estilo: EstiloBoton.claro, alTocar: () => Navigator.of(context).pop(-1)),
        ],
      ],
    );
  }
}

// ── Los equipos ──

typedef _PasoEq = ({PasoEquipos paso, int coord, bool desdeCrear});

class HojaEquipos extends StatefulWidget {
  const HojaEquipos({super.key, required this.e, this.inicio = PasoEquipos.lista, this.coordinador = 0});

  final TareasEstado e;
  final PasoEquipos inicio;
  final int coordinador;

  @override
  State<HojaEquipos> createState() => _HojaEquiposState();
}

class _HojaEquiposState extends State<HojaEquipos> {
  final List<_PasoEq> _pila = [];
  final Set<int> _miembros = {};

  /// El orden de la lista de gente se arma al entrar al paso (lo marcado arriba) y no salta al marcar.
  List<PersonaTarea> _orden = const [];
  String _busca = '';
  bool _enviando = false;
  String? _error;

  TareasEstado get _e => widget.e;
  _PasoEq get _paso => _pila.last;

  @override
  void initState() {
    super.initState();
    _e.addListener(_alCambiar);
    _ir(widget.inicio, coord: widget.coordinador, repintar: false);
  }

  @override
  void dispose() {
    _e.removeListener(_alCambiar);
    super.dispose();
  }

  void _alCambiar() {
    if (mounted) setState(() {});
  }

  void _ir(PasoEquipos paso, {int coord = 0, bool desdeCrear = false, bool repintar = true}) {
    _busca = '';
    _error = null;
    if (paso == PasoEquipos.miembros) {
      final d = _e.datos;
      final eq = d?.equipoDe(coord);
      _miembros
        ..clear()
        ..addAll(eq?.miembros ?? const []);
      _orden = [for (final p in d?.todos ?? const <PersonaTarea>[]) if (p.id != coord) p]
        ..sort((a, b) {
          final ma = _miembros.contains(a.id) ? 0 : 1, mb = _miembros.contains(b.id) ? 0 : 1;
          return ma != mb ? ma - mb : compararNombres(a.nombre, b.nombre);
        });
    }
    _pila.add((paso: paso, coord: coord, desdeCrear: desdeCrear));
    if (repintar) setState(() {});
  }

  void _atras() {
    if (_pila.length > 1) {
      setState(() {
        _pila.removeLast();
        _busca = '';
        _error = null;
      });
    }
  }

  Future<void> _mandar(Future<ResultadoTarea> Function() mandar) async {
    if (_enviando) return;
    setState(() {
      _enviando = true;
      _error = null;
    });
    final r = await mandar();
    if (!mounted) return;
    if (r.ok) {
      Navigator.of(context).pop(r.msg);
      return;
    }
    setState(() {
      _enviando = false;
      _error = r.msg;
    });
  }

  @override
  Widget build(BuildContext context) {
    final d = _e.datos;
    if (d == null) return const _Marco(titulo: 'Equipos', hijos: []);
    final p = _paso;
    final (titulo, hijos, pie) = switch (p.paso) {
      PasoEquipos.lista => ('Equipos', _lista(d), null),
      PasoEquipos.equipo => ('Equipo de ${d.persona(p.coord).primerNombre}', _equipo(d, p.coord), null),
      PasoEquipos.coordinador => ('Crear equipo', _coordinador(d), null),
      PasoEquipos.miembros => (d.equipoDe(p.coord) != null ? 'Editar equipo' : 'Crear equipo', _gente(d, p), _pieGente(d, p.coord)),
      PasoEquipos.deshacer => ('Deshacer el equipo', _deshacer(d, p.coord), null),
    };
    return PopScope(
      canPop: _pila.length <= 1 && !_enviando,
      onPopInvokedWithResult: (hecho, _) {
        if (!hecho && !_enviando) _atras();
      },
      child: _Marco(titulo: titulo, hijos: hijos, pie: pie),
    );
  }

  Widget _enlaceAtras(String texto) => Align(
        alignment: Alignment.centerLeft,
        child: EnlaceTarea(key: const ValueKey('t_eq_atras'), texto: texto, icono: Icons.chevron_left_rounded, alTocar: _enviando ? null : _atras),
      );

  List<Widget> _lista(DatosTareas d) {
    final eq = equiposOrdenados(d);
    final visibles = [for (final x in eq) if (nombreCoincide(d.persona(x.coordinador).nombre, _busca)) x];
    return [
      BotonTarea(key: const ValueKey('t_eq_crear'), texto: 'Crear equipo', icono: Icons.add_rounded, alTocar: () => _ir(PasoEquipos.coordinador)),
      const SizedBox(height: 12),
      if (eq.length > 8) ...[BuscadorTarea(alCambiar: (q) => setState(() => _busca = q)), const SizedBox(height: 10)],
      if (eq.isEmpty)
        const VacioTareas(titulo: 'Aún no hay equipos', texto: 'Crea uno: eliges quién coordina y a quién tiene a su cargo.', icono: Icons.groups_rounded, azul: true)
      else
        CajaLista(
          plana: true,
          sangria: 68,
          filas: [
            for (final x in visibles)
              FilaPersonaTarea(
                llave: ValueKey('t_eq_${x.coordinador}'),
                p: d.persona(x.coordinador),
                debajo: 'Coordina a ${nPersonas(x.miembros.length)}${x.ocultos > 0 ? ' · ${x.ocultos} sin cuenta' : ''}',
                derecha: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [CaritasTarea([for (final m in x.miembros) d.persona(m)]), Icon(Icons.chevron_right_rounded, color: tFlecha)],
                ),
                alTocar: () => _ir(PasoEquipos.equipo, coord: x.coordinador),
              ),
          ],
        ),
      const SizedBox(height: 12),
      Text('Son los mismos equipos de Planificación: lo que cambies aquí cambia también allá.', style: TextStyle(fontSize: 13.5, height: 1.4, color: tGris)),
    ];
  }

  List<Widget> _equipo(DatosTareas d, int c) {
    final eq = d.equipoDe(c);
    if (eq == null) return [_enlaceAtras('Equipos'), const _Texto('Ese equipo ya no existe.')];
    final pend = <int, int>{};
    for (final t in d.delEquipo) {
      if (t.pendiente) pend[t.para.id] = (pend[t.para.id] ?? 0) + 1;
    }
    final gente = [for (final m in eq.miembros) d.persona(m)]..sort((a, b) => compararNombres(a.nombre, b.nombre));
    final coord = d.persona(c);
    return [
      if (_pila.length > 1) _enlaceAtras('Equipos'),
      Container(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
        decoration: BoxDecoration(color: tAzulVelo, borderRadius: BorderRadius.circular(22)),
        child: Column(
          children: [
            CaraTarea(coord, lado: 64, aro: tPapel),
            const SizedBox(height: 8),
            Text(coord.nombre, textAlign: TextAlign.center, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, height: 1.2, color: tTinta)),
            Text('Coordina a ${nPersonas(eq.miembros.length)}', style: TextStyle(fontSize: 14, color: tGris)),
          ],
        ),
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: BotonTarea(
              key: const ValueKey('t_eq_ver_tareas'),
              texto: 'Ver sus tareas',
              alTocar: () {
                _e.elegirEquipo(c);
                Navigator.of(context).pop();
              },
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: BotonTarea(key: const ValueKey('t_eq_editar'), texto: 'Editar', icono: Icons.edit_outlined, estilo: EstiloBoton.claro, alTocar: () => _ir(PasoEquipos.miembros, coord: c)),
          ),
        ],
      ),
      const SizedBox(height: 16),
      Text('Su gente', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: tTinta2)),
      const SizedBox(height: 8),
      CajaLista(
        plana: true,
        sangria: 68,
        filas: [for (final m in gente) FilaPersonaTarea(p: m, debajo: (pend[m.id] ?? 0) > 0 ? '${pend[m.id]} por hacer' : 'Nada por hacer')],
      ),
      if (eq.ocultos > 0) ...[
        const SizedBox(height: 10),
        Text('Y ${eq.ocultos} sin cuenta activa en el sistema (como las tiendas de SIGEH): se quedan como están.', style: TextStyle(fontSize: 13.5, height: 1.4, color: tGris)),
      ],
      const SizedBox(height: 8),
      Align(
        alignment: Alignment.centerLeft,
        child: EnlaceTarea(key: const ValueKey('t_eq_deshacer'), texto: 'Deshacer el equipo', rojo: true, alTocar: () => _ir(PasoEquipos.deshacer, coord: c)),
      ),
    ];
  }

  List<Widget> _coordinador(DatosTareas d) {
    final todos = [...d.todos]..sort((a, b) => compararNombres(a.nombre, b.nombre));
    final visibles = [for (final p in todos) if (nombreCoincide(p.nombre, _busca)) p];
    return [
      if (_pila.length > 1) _enlaceAtras('Equipos'),
      Text.rich(
        TextSpan(children: [
          TextSpan(text: 'Paso 1 de 2. ', style: TextStyle(fontWeight: FontWeight.w800, color: tTinta)),
          const TextSpan(text: '¿Quién coordina? Tendrá a su cargo la gente que elijas después: le podrá asignar tareas y la verá en su Panel del equipo de Planificación.'),
        ]),
        style: TextStyle(fontSize: 13.5, height: 1.4, color: tGris),
      ),
      const SizedBox(height: 12),
      if (todos.length > 8) ...[BuscadorTarea(llave: const ValueKey('t_buscar_coord'), alCambiar: (q) => setState(() => _busca = q)), const SizedBox(height: 10)],
      CajaLista(
        plana: true,
        sangria: 68,
        filas: [
          for (final p in visibles)
            FilaPersonaTarea(
              llave: ValueKey('t_coord_${p.id}'),
              p: p,
              debajo: d.equipoDe(p.id) == null ? null : 'Ya coordina a ${nPersonas(d.equipoDe(p.id)!.miembros.length)}',
              derecha: Icon(Icons.chevron_right_rounded, color: tFlecha),
              alTocar: () => _ir(PasoEquipos.miembros, coord: p.id, desdeCrear: true),
            ),
        ],
      ),
    ];
  }

  List<Widget> _gente(DatosTareas d, _PasoEq p) {
    final c = p.coord;
    final eq = d.equipoDe(c);
    // En qué otros equipos está cada uno (se puede estar en varios; solo se informa).
    final en = <int, List<String>>{};
    for (final x in d.equipos) {
      if (x.coordinador == c) continue;
      for (final m in x.miembros) {
        (en[m] ??= []).add(d.persona(x.coordinador).primerNombre);
      }
    }
    final visibles = [for (final q in _orden) if (_miembros.contains(q.id) || nombreCoincide(q.nombre, _busca)) q];
    final n = _miembros.length;
    return [
      if (p.desdeCrear) _enlaceAtras('Cambiar quién coordina') else if (_pila.length > 1) _enlaceAtras('Volver'),
      Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(color: tAzulVelo, borderRadius: BorderRadius.circular(18)),
        child: Row(
          children: [
            CaraTarea(d.persona(c), lado: 38),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(d.persona(c).nombre, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: tTinta)),
                  Text('Coordina', style: TextStyle(fontSize: 13, color: tGris)),
                ],
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      RotuloTarea('${p.desdeCrear ? 'Paso 2 de 2. ' : ''}¿Quién está en su equipo?', extra: n == 0 ? '' : nPersonas(n)),
      if (_orden.length > 8) ...[BuscadorTarea(llave: const ValueKey('t_buscar_miembro'), alCambiar: (q) => setState(() => _busca = q)), const SizedBox(height: 10)],
      CajaLista(
        plana: true,
        sangria: 68,
        filas: [
          for (final q in visibles)
            FilaPersonaTarea(
              llave: ValueKey('t_miembro_${q.id}'),
              p: q,
              debajo: en[q.id] == null ? null : 'En el equipo de ${en[q.id]!.join(', ')}',
              marcada: _miembros.contains(q.id),
              alTocar: _enviando
                  ? null
                  : () => setState(() {
                        if (!_miembros.remove(q.id)) _miembros.add(q.id);
                        _error = null;
                      }),
            ),
        ],
      ),
      if (eq != null && eq.ocultos > 0) ...[
        const SizedBox(height: 10),
        Text('Además tiene ${eq.ocultos} sin cuenta activa en el sistema: no se tocan.', style: TextStyle(fontSize: 13.5, height: 1.4, color: tGris)),
      ],
    ];
  }

  Widget _pieGente(DatosTareas d, int c) {
    final existe = d.equipoDe(c) != null;
    // Los marcados en el orden de la lista (lo marcado arriba), como la web manda las claves de su objeto.
    final miembros = [for (final q in _orden) if (_miembros.contains(q.id)) q.id, for (final id in _miembros) if (!_orden.any((q) => q.id == id)) id];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_error != null) ...[ErrorTarea(_error!), const SizedBox(height: 10)],
        BotonTarea(
          key: const ValueKey('t_guardar_equipo'),
          texto: _enviando ? 'Guardando…' : (existe ? 'Guardar el equipo' : 'Crear el equipo'),
          cargando: _enviando,
          alTocar: () => _mandar(() => _e.guardarEquipo(c, miembros)),
        ),
      ],
    );
  }

  List<Widget> _deshacer(DatosTareas d, int c) {
    final eq = d.equipoDe(c);
    return [
      if (_pila.length > 1) _enlaceAtras('Volver al equipo'),
      _Texto('${d.persona(c).nombre} deja de coordinar a ${nPersonas(eq?.miembros.length ?? 0)}, aquí y en Planificación. Las tareas que ya asignó siguen como están.'),
      const SizedBox(height: 14),
      if (_error != null) ...[ErrorTarea(_error!), const SizedBox(height: 10)],
      BotonTarea(
        key: const ValueKey('t_deshacer_ok'),
        texto: _enviando ? 'Deshaciendo…' : 'Deshacer el equipo',
        estilo: EstiloBoton.peligro,
        cargando: _enviando,
        alTocar: () => _mandar(() => _e.deshacerEquipo(c)),
      ),
    ];
  }
}
