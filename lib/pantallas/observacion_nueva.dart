import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../api/api.dart';
import '../modelos/util.dart';
import '../ui/ficha_comun.dart';
import '../ui/tema.dart';
import '../ui/apariencia.dart';

/// Lo que devuelve: el texto para el aviso al guardarla, o null si se cerró sin guardar.
Future<String?> abrirObservacionNueva(BuildContext context, {required Api api, required int conv}) {
  return Navigator.of(context).push<String>(MaterialPageRoute<String>(builder: (_) => ObservacionNuevaPantalla(api: api, conv: conv)));
}

/// «Observación» (fase 6, 22 oct 2026): el formulario de `observaciones/chat.blade.php`. Las opciones salen de
/// `observaciones/escribir` (los tipos en que la persona es AUTORA, con sus orígenes y categorías) y se guarda con el
/// MISMO `crear` de la web. Un tipo con orígenes los exige: el servidor rechaza «Sin origen» con «Ese origen no vale
/// para este tipo», así que aquí ni se ofrece.
class ObservacionNuevaPantalla extends StatefulWidget {
  const ObservacionNuevaPantalla({super.key, required this.api, required this.conv});

  final Api api;
  final int conv;

  @override
  State<ObservacionNuevaPantalla> createState() => _ObservacionNuevaPantallaState();
}

class _ObservacionNuevaPantallaState extends State<ObservacionNuevaPantalla> {
  Map<String, dynamic>? _datos;
  String? _errorCarga;
  String? _error;
  bool _enviando = false;
  int? _tipo;
  int? _categoria;
  int? _origen;
  String _prioridad = 'media';
  final _desc = TextEditingController();
  final _fotos = <File>[];
  final _picker = ImagePicker();

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _desc.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    setState(() => _errorCarga = null);
    try {
      final d = exigirExito(await widget.api.get('/observaciones/escribir'));
      if (!mounted) return;
      final tipos = aListaDeMapas(d['tipos']);
      setState(() {
        _datos = d;
        _tipo = tipos.isEmpty ? null : aInt(tipos.first['id']);
      });
    } on ApiError catch (e) {
      if (mounted) setState(() => _errorCarga = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje);
    }
  }

  List<Map<String, dynamic>> get _tipos => aListaDeMapas(_datos?['tipos']);
  Map<String, dynamic> get _tipoActual => _tipos.where((t) => aInt(t['id']) == _tipo).firstOrNull ?? const {};
  List<Map<String, dynamic>> get _origenesDelTipo => aListaDeMapas(_tipoActual['origenes']);
  int get _maxFotos => aInt(_datos?['max_fotos']) > 0 ? aInt(_datos?['max_fotos']) : 4;

  Future<void> _agregarFoto(ImageSource fuente) async {
    if (_fotos.length >= _maxFotos) {
      avisoCorto(context, 'Como máximo $_maxFotos fotos.');
      return;
    }
    try {
      if (fuente == ImageSource.gallery) {
        final libres = _maxFotos - _fotos.length;
        final xs = await _picker.pickMultiImage(maxWidth: 1600, maxHeight: 1600, imageQuality: 65, limit: libres > 1 ? libres : null);
        if (xs.isEmpty || !mounted) return;
        setState(() => _fotos.addAll(xs.take(libres).map((x) => File(x.path))));
      } else {
        final x = await _picker.pickImage(source: fuente, maxWidth: 1600, maxHeight: 1600, imageQuality: 65);
        if (x == null || !mounted) return;
        setState(() => _fotos.add(File(x.path)));
      }
    } on PlatformException {
      if (mounted) avisoCorto(context, 'No se pudo abrir la cámara o la galería.', mal: true);
    }
  }

  Future<void> _enviar() async {
    FocusScope.of(context).unfocus();
    final desc = _desc.text.trim();
    String? error;
    if (_tipo == null) {
      error = 'Elige de qué tipo es.';
    } else if (desc.isEmpty) {
      error = 'Escribe la observación antes de enviarla.';
    } else if (_origenesDelTipo.isNotEmpty && _origen == null) {
      error = 'Elige el origen: este tipo lo pide.';
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      final r = exigirExito(await widget.api.enviarConFotos(
        '/observaciones/crear',
        campos: {
          'tipo_id': '$_tipo',
          'categoria_id': _categoria?.toString() ?? '',
          'location_id': _origen?.toString() ?? '',
          'prioridad': _prioridad,
          'descripcion': desc,
          // Su ficha queda en este chat (el grupo, si tiene la herramienta; si no, «Tú»).
          'desde_chat': '1',
          'conversacion_id': '${widget.conv}',
        },
        fotos: _fotos,
        nombres: [for (var i = 0; i < _fotos.length; i++) 'observacion-${i + 1}.jpg'],
      ));
      if (!mounted) return;
      final en = aTexto(r['ficha_en']);
      Navigator.of(context).pop('Observación enviada. Ya les llegó a quienes corresponde.${en.isEmpty ? '' : ' Su ficha quedó en $en.'}');
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _error = e.sinRed ? 'Sin conexión: no se envió. Revisa tu internet y vuelve a intentarlo.' : e.mensaje;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = _datos;
    return Scaffold(
      backgroundColor: pal.pantalla(pal.superficie),
      appBar: AppBar(
        backgroundColor: pal.fondo,
        surfaceTintColor: Colors.white,
        foregroundColor: pal.tinta,
        title: const Text('Nueva observación', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
      ),
      body: d == null
          ? CargandoFicha(error: _errorCarga, alReintentar: _errorCarga == null ? null : _cargar)
          : _tipos.isEmpty
              ? Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.edit_off_rounded, size: 46, color: pal.gris2),
                        SizedBox(height: 10),
                        Text('No puedes escribir observaciones todavía',
                            textAlign: TextAlign.center, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: pal.tinta)),
                        SizedBox(height: 6),
                        Text('No estás en la lista de autores de ningún tipo activo. Pídele a quien administra Observaciones que te añada.',
                            textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: pal.gris, height: 1.4)),
                      ],
                    ),
                  ),
                )
              : GestureDetector(onTap: () => FocusScope.of(context).unfocus(), child: _formulario()),
      bottomNavigationBar: d == null || _tipos.isEmpty ? null : _pie(),
    );
  }

  Widget _formulario() {
    final tipo = _tipoActual;
    final categorias = aListaDeMapas(tipo['categorias']);
    final origenes = _origenesDelTipo;
    final ubicaciones = origenes.isNotEmpty ? origenes : aListaDeMapas(_datos?['ubicaciones']);
    final prioridades = aMapa(_datos?['prioridades']);
    final descTipo = aTexto(tipo['descripcion']).trim();
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
      children: [
        _Caja(
          children: [
            const _Etiqueta('¿De qué tipo? *'),
            _Lista<int>(
              valor: _tipo,
              opciones: [for (final t in _tipos) (aInt(t['id']), aTexto(t['nombre']))],
              alElegir: (v) => setState(() {
                _tipo = v;
                // Lo elegido para otro tipo puede no valer en este.
                _categoria = null;
                _origen = null;
              }),
            ),
            if (descTipo.isNotEmpty)
              Padding(padding: const EdgeInsets.only(top: 6, left: 2), child: Text(descTipo, style: TextStyle(fontSize: 13, color: pal.gris, height: 1.35))),
            if (categorias.isNotEmpty) ...[
              const SizedBox(height: 14),
              const _Etiqueta('Categoría'),
              _Lista<int?>(
                valor: _categoria,
                opciones: [(null, 'Sin categoría'), for (final c in categorias) (aInt(c['id']), aTexto(c['nombre']))],
                alElegir: (v) => setState(() => _categoria = v),
              ),
            ],
            const SizedBox(height: 14),
            _Etiqueta(origenes.isNotEmpty ? 'Origen *' : 'Origen'),
            _Lista<int?>(
              valor: _origen,
              opciones: [
                if (origenes.isEmpty) (null, 'Sin origen'),
                for (final u in ubicaciones) (aInt(u['id']), aTexto(u['nombre'])),
              ],
              alElegir: (v) => setState(() => _origen = v),
            ),
          ],
        ),
        _Caja(
          children: [
            const _Etiqueta('Prioridad'),
            Row(
              children: [
                for (final e in (prioridades.isEmpty ? const {'alta': 'Alta', 'media': 'Media', 'baja': 'Baja'} : prioridades).entries) ...[
                  if (e.key != 'alta') const SizedBox(width: 8),
                  Expanded(child: _Prioridad(clave: e.key, texto: aTexto(e.value), activa: _prioridad == e.key, alTocar: () => setState(() => _prioridad = e.key))),
                ],
              ],
            ),
          ],
        ),
        _Caja(
          children: [
            const _Etiqueta('La observación *'),
            TextField(
              controller: _desc,
              minLines: 4,
              maxLines: 8,
              textCapitalization: TextCapitalization.sentences,
              style: const TextStyle(fontSize: 15.5),
              decoration: InputDecoration(
                hintText: 'Qué pasó, dónde y qué hace falta.',
                filled: true,
                fillColor: pal.tarjeta,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: pal.borde)),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: azulGhm, width: 1.6)),
              ),
            ),
          ],
        ),
        _Caja(
          children: [
            _Etiqueta('Fotos (hasta $_maxFotos)'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < _fotos.length; i++)
                  Stack(
                    children: [
                      ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.file(_fotos[i], width: 78, height: 78, fit: BoxFit.cover)),
                      Positioned(
                        right: 3,
                        top: 3,
                        child: GestureDetector(
                          onTap: () => setState(() => _fotos.removeAt(i)),
                          child: Container(
                            padding: const EdgeInsets.all(2),
                            decoration: const BoxDecoration(color: Color(0xB30F172A), shape: BoxShape.circle),
                            child: const Icon(Icons.close_rounded, size: 15, color: Colors.white),
                          ),
                        ),
                      ),
                    ],
                  ),
                if (_fotos.length < _maxFotos) ...[
                  _Anadir(icono: Icons.photo_camera_rounded, texto: 'Cámara', alTocar: () => _agregarFoto(ImageSource.camera)),
                  _Anadir(icono: Icons.photo_library_rounded, texto: 'Galería', alTocar: () => _agregarFoto(ImageSource.gallery)),
                ],
              ],
            ),
          ],
        ),
      ],
    );
  }

  Widget _pie() {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        decoration: BoxDecoration(color: pal.tarjeta, border: Border(top: BorderSide(color: pal.borde))),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error != null)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: pal.claro(Color(0xFFFDEEED)), borderRadius: BorderRadius.circular(12)),
                child: Text(_error!, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: pal.oscuro(Color(0xFFB42318)))),
              ),
            FilledButton(
              onPressed: _enviando ? null : _enviar,
              style: FilledButton.styleFrom(minimumSize: const Size(0, 50), backgroundColor: azulGhm),
              child: Text(_enviando ? 'Enviando…' : 'Enviar observación', style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
  }
}

class _Caja extends StatelessWidget {
  const _Caja({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16), border: Border.all(color: pal.borde)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
  }
}

class _Etiqueta extends StatelessWidget {
  const _Etiqueta(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6, left: 2),
      child: Text(texto, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.gris, letterSpacing: 0.2)),
    );
  }
}

class _Lista<T> extends StatelessWidget {
  const _Lista({required this.valor, required this.opciones, required this.alElegir});

  final T? valor;
  final List<(T, String)> opciones;
  final ValueChanged<T> alElegir;

  @override
  Widget build(BuildContext context) {
    final hay = opciones.any((o) => o.$1 == valor);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(12), border: Border.all(color: pal.borde)),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: hay ? valor : null,
          isExpanded: true,
          // Sin elegir sale la opción vacía («Sin categoría», «Sin origen») si la hay.
          hint: Text(opciones.where((o) => o.$1 == null).firstOrNull?.$2 ?? 'Elige…'),
          items: [for (final o in opciones) DropdownMenuItem<T>(value: o.$1, child: Text(o.$2, maxLines: 1, overflow: TextOverflow.ellipsis))],
          onChanged: (v) => alElegir(v as T),
        ),
      ),
    );
  }
}

class _Prioridad extends StatelessWidget {
  const _Prioridad({required this.clave, required this.texto, required this.activa, required this.alTocar});

  final String clave;
  final String texto;
  final bool activa;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final (fondo, letra) = switch (clave) {
      'alta' => (const Color(0xFFFDEEED), const Color(0xFFB42318)),
      'baja' => (const Color(0xFFE7F6ED), const Color(0xFF13753C)),
      _ => (const Color(0xFFFFF4E2), const Color(0xFF93540A)),
    };
    return Material(
      color: activa ? fondo : pal.tarjeta,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: activa ? letra : pal.borde, width: activa ? 2 : 1.5)),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: alTocar,
        child: Container(
          height: 46,
          alignment: Alignment.center,
          child: Text(texto, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.oscuro(activa ? letra : pal.tinta2))),
        ),
      ),
    );
  }
}

class _Anadir extends StatelessWidget {
  const _Anadir({required this.icono, required this.texto, required this.alTocar});

  final IconData icono;
  final String texto;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: pal.superficie,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: pal.borde, width: 1.5)),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: alTocar,
        child: SizedBox(
          width: 78,
          height: 78,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [Icon(icono, color: pal.oscuro(azulGhm)), const SizedBox(height: 4), Text(texto, style: TextStyle(fontSize: 12, color: pal.oscuro(azulGhm)))],
          ),
        ),
      ),
    );
  }
}
