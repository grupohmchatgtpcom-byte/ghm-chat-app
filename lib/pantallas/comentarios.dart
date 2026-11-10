import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../api/api.dart';
import '../estado/app_estado.dart';
import '../estado/comentarios_estado.dart';
import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../ui/abrir_archivo.dart';
import '../ui/caja_mensaje.dart';
import '../ui/camara.dart';
import '../ui/ficha_comun.dart';
import '../ui/ficha_tarjetas.dart';
import '../ui/fechas.dart';
import '../ui/panel_emojis.dart';
import '../ui/tema.dart';
import '../ui/texto_con_formato.dart';
import 'visor_imagenes.dart';
import '../ui/apariencia.dart';

/// Abre la conversación de comentarios de un documento (las Reglas de notificación: pedido, observación, asistencia,
/// aviso, cierre de caja, cobro).
/// Se abrieron los comentarios de un documento (10 nov 2026): el chat abierto quita esa ficha de sus botones «@» y 💬, que
/// el servidor ya da por vistos al abrirlos (`AvisosController::hilos`). Entre por donde entre: el botón de la ficha
/// también.
final comentariosAbiertos = StreamController<({String tipo, int id})>.broadcast();

Future<void> abrirComentarios(BuildContext context, Api api, {required String tipo, required int id, required String titulo}) {
  comentariosAbiertos.add((tipo: tipo, id: id));
  return Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ComentariosPantalla(api: api, tipo: tipo, entidad: id, titulo: titulo)));
}

/// La conversación de un documento (la ventana «Comentarios» de la web): arriba, fijada, la ficha como está hoy;
/// debajo los comentarios con sus fotos, citas y reacciones, y la caja para escribir. Abrirla es leerla.
class ComentariosPantalla extends StatefulWidget {
  const ComentariosPantalla({super.key, required this.api, required this.tipo, required this.entidad, required this.titulo});

  final Api api;
  final String tipo;
  final int entidad;
  final String titulo;

  @override
  State<ComentariosPantalla> createState() => _ComentariosPantallaState();
}

class _ComentariosPantallaState extends State<ComentariosPantalla> {
  late final HiloEstado _hilo = HiloEstado(api: widget.api, tipo: widget.tipo, entidad: widget.entidad);
  final _texto = TextEditingController();
  final _desplazar = ScrollController();
  final _fotos = <File>[];
  final _picker = ImagePicker();
  int _vistos = -1;
  bool _enviando = false;

  /// La mención que se está escribiendo: desde dónde hasta dónde va y a quién puede ser.
  ({int inicio, int fin, List<Miembro> items})? _mencion;

  static const _maxFotos = 4;

  @override
  void initState() {
    super.initState();
    _hilo.addListener(_alCambiar);
    _hilo.cargar();
    _texto.addListener(_buscarMencion);
  }

  // ── Las menciones (23 oct 2026, como la web: `comentMencDetectar`) ─────

  static final _antesDelCursor = RegExp(r'''(^|[\s(¿¡"'])@([^\s@]{0,40})$''');

  void _buscarMencion() {
    final t = _texto.text;
    final sel = _texto.selection;
    ({int inicio, int fin, List<Miembro> items})? nueva;
    if (_hilo.personas.isNotEmpty && sel.isValid && sel.isCollapsed && sel.baseOffset <= t.length) {
      final m = _antesDelCursor.firstMatch(t.substring(0, sel.baseOffset));
      if (m != null) {
        final escrito = m.group(2) ?? '';
        final q = normalNombre(escrito);
        final items = [
          for (final p in _hilo.personas)
            if (!p.yo && (q.isEmpty || normalNombre(p.nombre).startsWith(q) || normalNombre(p.nombre).split(' ').any((x) => x.startsWith(q)))) p,
        ].take(40).toList();
        if (items.isNotEmpty) nueva = (inicio: sel.baseOffset - escrito.length - 1, fin: sel.baseOffset, items: items);
      }
    }
    if (nueva != _mencion && mounted) setState(() => _mencion = nueva);
  }

  void _elegirMencion(Miembro? p) {
    final m = _mencion;
    if (m == null || p == null) return;
    final t = _texto.text;
    final texto = '@${p.nombre} ';
    final fin = m.fin > t.length ? t.length : m.fin;
    _texto.value = TextEditingValue(text: t.replaceRange(m.inicio, fin < m.inicio ? m.inicio : fin, texto), selection: TextSelection.collapsed(offset: m.inicio + texto.length));
    setState(() => _mencion = null);
  }

  @override
  void dispose() {
    _hilo.removeListener(_alCambiar);
    _hilo.dispose();
    _texto.dispose();
    _desplazar.dispose();
    super.dispose();
  }

  /// Al llegar algo nuevo, abajo del todo (como un chat).
  void _alCambiar() {
    final n = _hilo.comentarios.length + _hilo.pendientes.length;
    if (n != _vistos) {
      final primera = _vistos < 0;
      _vistos = n;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_desplazar.hasClients) return;
        final fin = _desplazar.position.maxScrollExtent;
        if (primera) {
          _desplazar.jumpTo(fin);
        } else {
          _desplazar.animateTo(fin, duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
        }
      });
    }
  }

  Future<void> _elegirFotos() async {
    final libres = _maxFotos - _fotos.length;
    if (libres <= 0) {
      avisoCorto(context, 'Son hasta $_maxFotos fotos.');
      return;
    }
    final origen = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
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
      final List<XFile> xs;
      if (origen == ImageSource.camera) {
        final x = await tomarFotoEnLaApp(context, lado: 1600, calidad: 72);
        xs = x == null ? const [] : [x];
      } else {
        xs = await _picker.pickMultiImage(maxWidth: 1600, maxHeight: 1600, imageQuality: 72, limit: libres > 1 ? libres : null);
      }
      if (!mounted || xs.isEmpty) return;
      setState(() => _fotos.addAll(xs.take(libres).map((x) => File(x.path))));
    } on PlatformException {
      if (mounted) avisoCorto(context, 'No se pudo abrir la cámara o la galería.');
    }
  }

  Future<void> _enviar() async {
    if (_enviando) return;
    final miNombre = context.read<AppEstado>().arranque?.nombre ?? '';
    final texto = _texto.text;
    final fotos = List<File>.from(_fotos);
    setState(() => _enviando = true);
    final error = await _hilo.comentar(texto, fotos: fotos, miNombre: miNombre);
    if (!mounted) return;
    setState(() => _enviando = false);
    if (error != null) {
      avisoCorto(context, error, mal: true);
      return;
    }
    _texto.clear();
    setState(_fotos.clear);
  }

  Future<void> _menu(Comentario c) async {
    final accion = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (hoja) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (final e in const ['👍', '❤️', '✅', '❗', '🔥', '😂', '🙏'])
                    InkWell(
                      borderRadius: BorderRadius.circular(24),
                      onTap: () => Navigator.of(hoja).pop('r:$e'),
                      child: Container(
                        width: 42,
                        height: 42,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(shape: BoxShape.circle, color: c.mia == e ? pal.claro(Color(0xFFDBEAFE)) : null),
                        child: Text(e, style: const TextStyle(fontSize: 24)),
                      ),
                    ),
                  IconButton(onPressed: () => Navigator.of(hoja).pop('mas'), icon: Icon(Icons.add_circle_outline_rounded, color: pal.gris)),
                ],
              ),
            ),
            const Divider(),
            ListTile(leading: const Icon(Icons.reply_rounded), title: const Text('Responder'), onTap: () => Navigator.of(hoja).pop('responder')),
            if (c.texto.trim().isNotEmpty)
              ListTile(leading: const Icon(Icons.copy_rounded), title: const Text('Copiar'), onTap: () => Navigator.of(hoja).pop('copiar')),
            if (c.reacciones.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.emoji_emotions_outlined),
                title: Text('${c.reacciones.values.fold<int>(0, (a, b) => a + b)} reacciones'),
                onTap: () => Navigator.of(hoja).pop('quienes'),
              ),
          ],
        ),
      ),
    );
    if (accion == null || !mounted) return;
    if (accion.startsWith('r:')) {
      await _reaccionar(c, accion.substring(2));
    } else if (accion == 'mas') {
      final e = await elegirEmojiParaReaccionar(context);
      if (e != null && mounted) await _reaccionar(c, e);
    } else if (accion == 'responder') {
      _hilo.responderA(c);
    } else if (accion == 'copiar') {
      await Clipboard.setData(ClipboardData(text: c.texto));
      if (mounted) avisoCorto(context, 'Copiado.');
    } else if (accion == 'quienes') {
      await _quienes(c);
    }
  }

  Future<void> _reaccionar(Comentario c, String emoji) async {
    final error = await _hilo.reaccionar(c, emoji);
    if (error != null && mounted) avisoCorto(context, error, mal: true);
  }

  Future<void> _quienes(Comentario c) {
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (hoja) => SafeArea(
        top: false,
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final e in c.reacciones.keys)
              for (final q in c.quienes[e] ?? const <({int id, String nombre})>[])
                ListTile(leading: Text(e, style: const TextStyle(fontSize: 22)), title: Text(q.nombre)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Comentarios'),
            Text(widget.titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: pal.gris, fontWeight: FontWeight.w500)),
          ],
        ),
        actions: [
          ListenableBuilder(
            listenable: _hilo,
            builder: (context, _) => _hilo.enlace.isEmpty
                ? const SizedBox.shrink()
                : IconButton(
                    tooltip: 'Abrir en el sistema',
                    onPressed: () => abrirEnlace(context, urlDelSitio(_hilo.enlace)),
                    icon: const Icon(Icons.open_in_new_rounded),
                  ),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: _hilo,
        builder: (context, _) {
          if (_hilo.cargando && _hilo.comentarios.isEmpty && _hilo.ficha == null) return const CargandoFicha();
          if (_hilo.error != null && _hilo.comentarios.isEmpty) return CargandoFicha(error: _hilo.error, alReintentar: _hilo.cargar);
          return Column(
            children: [
              Expanded(child: _lista()),
              _caja(),
            ],
          );
        },
      ),
    );
  }

  Widget _lista() {
    final todos = [..._hilo.comentarios, ..._hilo.pendientes];
    final filas = <Widget>[_fijada()];
    if (_hilo.hayMas) {
      filas.add(Center(
        child: TextButton(
          onPressed: _hilo.cargandoAnteriores ? null : _hilo.cargarAnteriores,
          child: Text(_hilo.cargandoAnteriores ? 'Cargando…' : 'Ver comentarios anteriores'),
        ),
      ));
    }
    if (_hilo.hilo == 0) {
      filas.add(Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
        child: Text(
          widget.tipo == 'pedido' ? 'Todavía nadie ha comentado este pedido. Escribe el primero.' : 'Ya no formas parte de ninguna conversación sobre este documento.',
          textAlign: TextAlign.center,
          style: TextStyle(color: pal.gris, fontSize: 13.5),
        ),
      ));
    } else if (todos.isEmpty) {
      filas.add(Padding(
        padding: EdgeInsets.all(20),
        child: Text('Conversación iniciada. Todavía no hay comentarios.', textAlign: TextAlign.center, style: TextStyle(color: pal.gris, fontSize: 13.5)),
      ));
    } else {
      filas.add(Padding(
        padding: const EdgeInsets.only(top: 6, bottom: 4),
        child: Center(
          child: Text(_hilo.regla.isEmpty ? 'Conversación iniciada' : 'Conversación · ${_hilo.regla}',
              style: TextStyle(fontSize: 11.5, color: pal.gris2, fontWeight: FontWeight.w600)),
        ),
      ));
    }
    DateTime? anterior;
    for (final c in todos) {
      if (anterior == null || !mismoDia(anterior, c.fecha)) {
        filas.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(color: pal.claro(Color(0xFFE2E8F0)), borderRadius: BorderRadius.circular(10)),
              child: Text(separadorDeDia(c.fecha), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: pal.oscuro(Color(0xFF475569)))),
            ),
          ),
        ));
      }
      anterior = c.fecha;
      filas.add(_Burbuja(
        c: c,
        mio: c.usuarioId == _hilo.yo,
        menciones: _hilo.nombres,
        alMantener: c.id > 0 ? () => _menu(c) : null,
        alTocarReaccion: c.id > 0 ? (e) => _reaccionar(c, e) : null,
        alVerFotos: (i) => verImagenes(context, [for (final f in c.fotos) NetworkImage(f)], inicial: i, titulo: c.autor),
      ));
    }
    return ListView(controller: _desplazar, padding: const EdgeInsets.fromLTRB(12, 12, 12, 16), children: filas);
  }

  /// La ficha del documento, fijada arriba («📌 Sobre esto se comenta»).
  Widget _fijada() {
    final f = _hilo.ficha;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.only(left: 4, bottom: 6),
          child: Text('📌 Sobre esto se comenta', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.oscuro(Color(0xFF475569)))),
        ),
        if (f != null)
          TarjetaFicha(
            ficha: FichaAccion(clave: widget.tipo, entidadTipo: widget.tipo, entidadId: widget.entidad, snapshot: f),
            contexto: ContextoFicha(api: widget.api, conv: _hilo.convPropia, enHilo: true, miId: _hilo.yo),
          )
        else
          CajaFicha(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_hilo.titulo.isEmpty ? widget.titulo : _hilo.titulo, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta)),
                if (_hilo.enlace.isNotEmpty)
                  BotonFicha(texto: 'Ver el documento ↗', claro: true, alTocar: () => abrirEnlace(context, urlDelSitio(_hilo.enlace))),
              ],
            ),
          ),
      ],
    );
  }

  Widget _caja() {
    final r = _hilo.respondiendo;
    final puede = _hilo.hilo > 0 || widget.tipo == 'pedido';
    if (!puede) return const SizedBox.shrink();
    return Material(
      color: pal.tarjeta,
      elevation: 8,
      shadowColor: const Color(0x330F172A),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (r != null)
                Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
                  decoration: BoxDecoration(
                    color: pal.superficie,
                    border: Border(left: BorderSide(color: pal.azulPrimario, width: 3)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Respondiendo a ${r.autor}', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: pal.azulPrimario)),
                            Text(r.texto.isEmpty ? '📷 Foto' : r.texto, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: pal.tinta2)),
                          ],
                        ),
                      ),
                      IconButton(onPressed: () => _hilo.responderA(null), icon: const Icon(Icons.close_rounded, size: 20)),
                    ],
                  ),
                ),
              if (_fotos.isNotEmpty)
                SizedBox(
                  height: 64,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (var i = 0; i < _fotos.length; i++)
                        Padding(
                          padding: const EdgeInsets.only(right: 6, bottom: 6),
                          child: Stack(
                            children: [
                              ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.file(_fotos[i], width: 58, height: 58, fit: BoxFit.cover)),
                              Positioned(
                                right: 0,
                                top: 0,
                                child: GestureDetector(
                                  onTap: () => setState(() => _fotos.removeAt(i)),
                                  child: Container(
                                    decoration: const BoxDecoration(color: Color(0xB30F172A), shape: BoxShape.circle),
                                    child: const Icon(Icons.close_rounded, size: 16, color: Colors.white),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              if (_mencion != null) ListaMenciones(items: _mencion!.items, total: _mencion!.items.length, alElegir: _elegirMencion),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  IconButton(
                    tooltip: 'Foto',
                    onPressed: _hilo.hilo > 0 ? _elegirFotos : null,
                    icon: Icon(Icons.attach_file_rounded, color: pal.gris),
                  ),
                  Expanded(
                    child: TextField(
                      controller: _texto,
                      minLines: 1,
                      maxLines: 5,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        hintText: 'Escribe un comentario…',
                        isDense: true,
                        filled: true,
                        fillColor: pal.superficie,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(22), borderSide: BorderSide.none),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton.filled(
                    onPressed: _enviando ? null : _enviar,
                    style: IconButton.styleFrom(backgroundColor: pal.azulPrimario, foregroundColor: Colors.white),
                    icon: _enviando
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.send_rounded, size: 20),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Burbuja extends StatelessWidget {
  const _Burbuja({required this.c, required this.mio, this.menciones = const [], this.alMantener, this.alTocarReaccion, required this.alVerFotos});

  final Comentario c;
  final bool mio;

  /// Los nombres de quienes reciben el documento: sus menciones salen resaltadas.
  final List<String> menciones;
  final VoidCallback? alMantener;
  final void Function(String emoji)? alTocarReaccion;
  final void Function(int i) alVerFotos;

  @override
  Widget build(BuildContext context) {
    final ancho = MediaQuery.sizeOf(context).width * 0.78;
    final burbuja = GestureDetector(
      onLongPress: alMantener,
      onTap: alMantener,
      child: Container(
        constraints: BoxConstraints(maxWidth: ancho),
        padding: EdgeInsets.all(c.fotos.isNotEmpty ? 3 : 0),
        decoration: BoxDecoration(
          // Las burbujas del chat (27 oct 2026): con las fijas de día (`burbujaMia` celeste, `burbujaOtro` blanca), de
          // noche el texto ya claro no se leía sobre ellas. Las de la paleta cambian con el tema y con la noche.
          color: mio ? pal.tgBurbujaMia : pal.tgBurbujaOtro,
          border: Border.all(color: mio ? pal.claro(bordeBurbujaMia) : pal.borde),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(11),
            topRight: const Radius.circular(11),
            bottomLeft: Radius.circular(mio ? 11 : 2),
            bottomRight: Radius.circular(mio ? 2 : 11),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (c.fotos.length == 1)
              GestureDetector(
                onTap: () => alVerFotos(0),
                child: ClipRRect(borderRadius: BorderRadius.circular(9), child: FotoDeRed(c.fotos.first, alto: 200, ancho: ancho)),
              )
            else if (c.fotos.length > 1)
              SizedBox(
                width: ancho,
                child: GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 3,
                  crossAxisSpacing: 3,
                  children: [
                    for (var i = 0; i < c.fotos.length; i++)
                      GestureDetector(onTap: () => alVerFotos(i), child: ClipRRect(borderRadius: BorderRadius.circular(8), child: FotoDeRed(c.fotos[i]))),
                  ],
                ),
              ),
            Padding(
              padding: EdgeInsets.fromLTRB(c.fotos.isNotEmpty ? 7 : 10, c.fotos.isNotEmpty ? 5 : 7, 10, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (c.cita != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 5),
                      padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
                      decoration: BoxDecoration(
                        color: const Color(0x0D0F172A),
                        borderRadius: BorderRadius.circular(6),
                        border: Border(left: BorderSide(color: mio ? pal.tgCitaMia : pal.azulPrimario, width: 3)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(c.cita!.autor, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12, color: mio ? pal.tgCitaMia : pal.azulPrimario)),
                          Text(c.cita!.texto.isEmpty && c.cita!.foto ? '📷 Foto' : c.cita!.texto,
                              maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: pal.texto)),
                        ],
                      ),
                    ),
                  if (c.texto.trim().isNotEmpty)
                    Text.rich(textoConFormato(c.texto, TextStyle(fontSize: 14, color: pal.texto, height: 1.35),
                        menciones: menciones, yo: context.read<AppEstado>().arranque?.nombre ?? '')),
                  Align(
                    alignment: Alignment.centerRight,
                    widthFactor: 1,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(c.enviando ? '🕛 enviando' : horaDeBurbuja(c.fecha),
                          style: TextStyle(fontSize: 10, color: mio ? pal.tgHoraMia : pal.tgHoraOtro)),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Column(
        crossAxisAlignment: mio ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          if (!mio)
            Padding(
              padding: const EdgeInsets.only(left: 42, bottom: 2),
              child: Text(c.autor, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: colorDeNombre(c.usuarioId, c.autor))),
            ),
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (!mio) ...[
                Container(
                  width: 32,
                  height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: colorDeNombre(c.usuarioId, c.autor)),
                  child: Text(inicialesDe(c.autor), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Colors.white)),
                ),
                const SizedBox(width: 8),
              ],
              Flexible(child: burbuja),
            ],
          ),
          if (c.reacciones.isNotEmpty)
            Padding(
              padding: EdgeInsets.only(top: 3, left: mio ? 0 : 40),
              child: Wrap(
                spacing: 4,
                children: [
                  for (final e in c.reacciones.entries)
                    GestureDetector(
                      onTap: alTocarReaccion == null ? null : () => alTocarReaccion!(e.key),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: c.mia == e.key ? pal.claro(Color(0xFFDBEAFE)) : pal.tarjeta,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: c.mia == e.key ? pal.claro(const Color(0xFF93C5FD)) : pal.borde),
                        ),
                        child: Text('${e.key} ${e.value}', style: const TextStyle(fontSize: 12.5)),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
