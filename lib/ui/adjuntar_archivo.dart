import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/archivos.dart';
import '../api/medios_telefono.dart';
import '../modelos/mensaje.dart';
import 'adjuntar.dart';
import 'apariencia.dart';

/// Algo de «Archivos recientes» o de «Lo que bajaste del chat»: una foto, un video o un audio del teléfono, o un
/// archivo bajado del chat.
class ElementoDeArchivo {
  ElementoDeArchivo.medio(MedioTelefono m)
      : clave = 'm${m.id}',
        nombre = m.nombre.isNotEmpty ? m.nombre : 'Archivo',
        mime = m.mime.isNotEmpty ? m.mime : mimeDeNombre(m.nombre),
        fecha = m.fecha,
        medio = m,
        bajado = null,
        tamanio = 0;

  ElementoDeArchivo.bajado(ArchivoBajado b)
      : clave = 'b${b.ruta}',
        nombre = b.nombre,
        mime = b.mime,
        fecha = b.fecha,
        medio = null,
        bajado = b,
        tamanio = b.tamanio;

  final String clave;
  final String nombre;
  final String mime;
  final DateTime fecha;
  final MedioTelefono? medio;
  final ArchivoBajado? bajado;

  /// Lo que pesa (de un medio del teléfono se pregunta al pintarlo).
  int tamanio;
}

/// Lo de «Archivo» mientras la hoja está abierta.
class ArchivoControl extends ChangeNotifier {
  ArchivoControl({required this.fuente, this.archivos});

  final FuenteDeMedios fuente;
  final Archivos? archivos;

  static const cuantosRecientes = 40;

  bool cargando = true;
  bool _empezado = false;
  bool _cerrado = false;

  /// Si se ven las fotos, videos y audios del teléfono (si no, solo lo bajado del chat, con una línea que lo dice).
  bool conMedios = false;
  List<ElementoDeArchivo> recientes = const [];
  List<ElementoDeArchivo> bajados = const [];

  /// Dentro de «GHM Chat»: la lista de lo bajado.
  bool viendoBajados = false;
  final List<ElementoDeArchivo> elegidos = [];
  bool preparando = false;

  /// «Permitir» y Android ni preguntó (el permiso de fotos se negó para siempre): la línea pasa a «Abrir ajustes».
  bool sinPreguntar = false;
  bool _enAjustes = false;

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  Future<void> empezar() async {
    if (_empezado) return;
    _empezado = true;
    await recargar();
  }

  Future<void> recargar() async {
    cargando = true;
    _avisar();
    final permisos = await Future.wait([fuente.permiso(audio: false, pedir: false), fuente.permiso(audio: true, pedir: false)]);
    conMedios = permisos.any((p) => p == PermisoMedios.todo || p == PermisoMedios.parcial);
    final medios = conMedios ? await fuente.recientes(cuantosRecientes) : const <MedioTelefono>[];
    final b = await archivos?.bajados() ?? const <ArchivoBajado>[];
    if (_cerrado) return;
    bajados = [for (final x in b) ElementoDeArchivo.bajado(x)];
    recientes = ([...medios.map(ElementoDeArchivo.medio), ...bajados]..sort((a, b) => b.fecha.compareTo(a.fecha))).take(cuantosRecientes).toList();
    cargando = false;
    _avisar();
  }

  /// Pide el permiso de fotos y videos (lo reciente del teléfono) y vuelve a leer. Si Android ya no pregunta, lo dice la
  /// línea (14 nov 2026: antes el botón no hacía nada).
  Future<void> pedirPermiso() async {
    final p = await fuente.permiso(audio: false);
    sinPreguntar = p == PermisoMedios.denegadoSiempre;
    await recargar();
  }

  /// «Abrir ajustes», cuando Android ya no pregunta.
  Future<void> abrirAjustes() async {
    _enAjustes = true;
    await fuente.abrirAjustes();
  }

  /// De vuelta de los ajustes: se vuelve a leer, por si allí dio el permiso.
  Future<void> alVolver() async {
    if (!_enAjustes || _cerrado) return;
    _enAjustes = false;
    await recargar();
  }

  bool elegido(ElementoDeArchivo e) => elegidos.any((x) => x.clave == e.clave);

  void alternar(ElementoDeArchivo e) {
    final i = elegidos.indexWhere((x) => x.clave == e.clave);
    if (i >= 0) {
      elegidos.removeAt(i);
    } else {
      elegidos.add(e);
    }
    _avisar();
  }

  void verBajados(bool si) {
    viendoBajados = si;
    _avisar();
  }

  /// Junta lo marcado, el original tal cual y como documento, y se lo da a [terminar] aunque entretanto se haya cambiado
  /// de pestaña (14 nov 2026). Los que ya no se pudieron leer van en [AdjuntarArchivos.ilegibles]. Devuelve el aviso si
  /// no salió ninguno.
  Future<String?> enviar(void Function(Adjuntado) terminar) async {
    if (preparando || elegidos.isEmpty) return null;
    preparando = true;
    _avisar();
    final lista = <EnvioArchivo>[];
    var fallaron = 0;
    try {
      for (final e in List.of(elegidos)) {
        final b = e.bajado;
        final m = e.medio;
        if (b != null) {
          lista.add(EnvioArchivo(ruta: b.ruta, nombre: b.nombre, mime: b.mime, comoDocumento: true));
        } else if (m != null) {
          final a = await fuente.original(m);
          if (a == null) {
            fallaron++;
          } else {
            lista.add(EnvioArchivo(ruta: a.ruta, nombre: a.nombre, mime: a.mime, comoDocumento: true));
          }
        }
      }
    } finally {
      preparando = false;
      _avisar();
    }
    if (_cerrado) return null;
    if (lista.isEmpty) return 'No se pudieron leer del teléfono.';
    terminar(AdjuntarArchivos(lista, ilegibles: fallaron));
    return null;
  }

  @override
  void dispose() {
    _cerrado = true;
    super.dispose();
  }
}

/// La pestaña Archivo, como la de Telegram: arriba «Almacenamiento interno», «GHM Chat» (lo bajado del chat) y «Galería»
/// (imágenes sin compresión); debajo, «Archivos recientes». Todo sale como documento, el archivo tal cual. Android 13 no
/// deja listar los documentos de otras apps sin el permiso de «todos los archivos» (que no se pide): lo reciente es lo
/// de fotos, videos y audio del teléfono y lo que la app bajó del chat; lo demás, con el selector del sistema.
class PestanaArchivo extends StatefulWidget {
  const PestanaArchivo({super.key, required this.control, required this.scroll, required this.terminar});

  final ArchivoControl control;
  final ScrollController scroll;
  final void Function(Adjuntado) terminar;

  @override
  State<PestanaArchivo> createState() => _PestanaArchivoState();
}

class _PestanaArchivoState extends State<PestanaArchivo> {
  ArchivoControl get c => widget.control;

  @override
  void initState() {
    super.initState();
    unawaited(c.empezar());
  }

  /// Del selector del sistema, tal cual y como documento.
  Future<void> _delSistema(Future<List<ArchivoListo>> Function() elegir) async {
    try {
      final xs = await elegir();
      if (!mounted || xs.isEmpty) return;
      widget.terminar(AdjuntarArchivos([for (final x in xs) EnvioArchivo(ruta: x.ruta, nombre: x.nombre, mime: x.mime, comoDocumento: true)]));
    } on PlatformException {
      if (mounted) avisoAdjuntar(context, 'No se pudo abrir el selector de archivos.');
    }
  }

  Future<void> _enviar() async {
    final error = await c.enviar(widget.terminar);
    if (error != null && mounted) avisoAdjuntar(context, error);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) => PopScope(
        // Dentro de «GHM Chat», «atrás» vuelve a «Archivo».
        canPop: !c.viendoBajados,
        onPopInvokedWithResult: (hecho, _) {
          if (!hecho && c.viendoBajados) c.verBajados(false);
        },
        child: Stack(
          children: [
            // Sin cruzar las dos listas: las dos usarían el mismo desplazamiento de la hoja a la vez.
            c.viendoBajados ? _bajados() : _principal(),
            Positioned(right: 16, bottom: 14, child: BotonEnviarAdjuntos(cuantos: c.elegidos.length, ocupado: c.preparando, alTocar: _enviar)),
          ],
        ),
      ),
    );
  }

  Widget _principal() {
    final s = SelectoresDelSistema.instancia;
    return ListView(
      key: const ValueKey('archivo_principal'),
      controller: widget.scroll,
      padding: const EdgeInsets.only(bottom: 84),
      children: [
        TarjetaAdjuntar(
          children: [
            FilaAdjuntar(
              icono: Icons.folder_rounded,
              color: const Color(0xFF4CAF50),
              titulo: 'Almacenamiento interno',
              subtitulo: 'Explora tu sistema de archivos',
              alTocar: () => _delSistema(s.archivos),
            ),
            FilaAdjuntar(
              icono: Icons.forum_rounded,
              color: const Color(0xFF3D8EF0),
              titulo: 'GHM Chat',
              subtitulo: 'Lo que bajaste del chat',
              alTocar: () => c.verBajados(true),
            ),
            FilaAdjuntar(
              icono: Icons.image_rounded,
              color: const Color(0xFFF2B233),
              titulo: 'Galería',
              subtitulo: 'Envía imágenes sin compresión',
              alTocar: () => _delSistema(s.fotosOriginales),
            ),
          ],
        ),
        TarjetaAdjuntar(
          titulo: 'Archivos recientes',
          margen: const EdgeInsets.fromLTRB(8, 10, 8, 0),
          children: [
            if (c.cargando && c.recientes.isEmpty) ...[for (var i = 0; i < 4; i++) const FilaEsqueleto()],
            for (final e in c.recientes) _FilaArchivo(elemento: e, control: c),
            if (!c.cargando && c.recientes.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                child: Text('Aquí sale lo último de tus fotos, videos y audios, y lo que bajes del chat.', style: TextStyle(fontSize: 13.5, color: pal.gris)),
              ),
            if (!c.cargando && !c.conMedios)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 8, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        c.sinPreguntar
                            ? 'Android ya no lo pregunta: para ver lo reciente del teléfono, da el permiso de fotos y videos en sus ajustes.'
                            : 'Para ver lo reciente del teléfono, dale permiso a tus fotos y videos.',
                        style: TextStyle(fontSize: 13, color: pal.gris),
                      ),
                    ),
                    c.sinPreguntar
                        ? TextButton(onPressed: c.abrirAjustes, child: const Text('Abrir ajustes'))
                        : TextButton(onPressed: c.pedirPermiso, child: const Text('Permitir')),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _bajados() {
    final bajados = c.bajados;
    return CustomScrollView(
      key: const ValueKey('archivo_bajados'),
      controller: widget.scroll,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 8, 0),
            child: Row(
              children: [
                IconButton(tooltip: 'Volver', onPressed: () => c.verBajados(false), icon: Icon(Icons.arrow_back_rounded, color: pal.tinta)),
                Expanded(child: Text('Lo que bajaste del chat', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: pal.tinta))),
              ],
            ),
          ),
        ),
        if (bajados.isEmpty)
          SliverToBoxAdapter(
            child: TarjetaAdjuntar(
              margen: const EdgeInsets.fromLTRB(8, 0, 8, 0),
              children: [
                if (c.cargando) ...[for (var i = 0; i < 3; i++) const FilaEsqueleto()],
                if (!c.cargando)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      'Todavía no has bajado nada. Lo que abras en una conversación (documentos, fotos en grande, audios) queda aquí.',
                      style: TextStyle(fontSize: 13.5, color: pal.gris, height: 1.35),
                    ),
                  ),
              ],
            ),
          )
        else
          // Lo bajado no tiene tope: una fila por archivo, armada (y con su miniatura) solo cuando se ve.
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            sliver: SliverList.builder(
              itemCount: bajados.length,
              itemBuilder: (context, i) => CeldaDeTarjeta(
                primera: i == 0,
                ultima: i == bajados.length - 1,
                child: _FilaArchivo(key: ValueKey(bajados[i].clave), elemento: bajados[i], control: c),
              ),
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 84)),
      ],
    );
  }
}

/// Una fila de archivo: la miniatura (o el cuadrito de su tipo), el nombre y lo que pesa. Tocarla la marca.
class _FilaArchivo extends StatefulWidget {
  const _FilaArchivo({super.key, required this.elemento, required this.control});

  final ElementoDeArchivo elemento;
  final ArchivoControl control;

  @override
  State<_FilaArchivo> createState() => _FilaArchivoState();
}

class _FilaArchivoState extends State<_FilaArchivo> {
  @override
  void initState() {
    super.initState();
    final e = widget.elemento;
    final m = e.medio;
    if (m != null && e.tamanio == 0) {
      widget.control.fuente.tamanio(m).then((t) {
        if (t > 0 && mounted) setState(() => e.tamanio = t);
      });
    }
  }

  ImageProvider? _miniatura() {
    final e = widget.elemento;
    final m = e.medio;
    if (m != null) return widget.control.fuente.miniatura(m, lado: 140);
    final b = e.bajado;
    if (b != null && b.mime.startsWith('image/')) return ResizeImage(FileImage(File(b.ruta)), width: 140, allowUpscaling: false);
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.elemento;
    final c = widget.control;
    final elegido = c.elegido(e);
    final img = _miniatura();
    final detalle = [tamanioLegible(e.tamanio), if (e.medio?.esVideo ?? false) e.medio!.duracionLegible].where((s) => s.isNotEmpty).join(' · ');
    return Semantics(
      button: true,
      selected: elegido,
      child: InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          c.alternar(e);
        },
        child: Container(
          color: elegido ? pal.seleccion : null,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            children: [
              SizedBox(
                width: 48,
                height: 48,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: img == null
                            ? IconoDeArchivo(nombre: e.nombre, mime: e.mime, tamano: 48)
                            : Image(
                                image: img,
                                fit: BoxFit.cover,
                                gaplessPlayback: true,
                                errorBuilder: (context, error, stack) => IconoDeArchivo(nombre: e.nombre, mime: e.mime, tamano: 48),
                              ),
                      ),
                    ),
                    if (elegido) const Positioned(right: -4, bottom: -4, child: CirculoElegido(numero: 1, conNumero: false)),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(e.nombre, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: pal.tinta)),
                    if (detalle.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(detalle, style: TextStyle(fontSize: 13, color: pal.gris)),
                    ],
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
