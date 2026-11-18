import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/medios_telefono.dart';
import '../pantallas/enviar_media.dart';
import 'adjuntar.dart';
import 'apariencia.dart';
import 'fechas.dart';
import 'tema.dart';

/// Lo de la galería mientras la hoja está abierta (si se cambia de pestaña y se vuelve, sigue lo elegido).
class GaleriaControl extends ChangeNotifier {
  GaleriaControl(this.fuente);

  final FuenteDeMedios fuente;

  /// Las que se cargan de una vez al bajar.
  static const porPagina = 60;

  /// Hasta [maximoDeUnaVez] de una vez (18 nov 2026; hasta entonces 10, como el selector de antes).
  static const maximo = maximoDeUnaVez;

  /// Cuántas fotos se achican a la vez al preparar el envío: con 200, una tras otra tardaba casi un minuto.
  static const paralelas = 4;

  /// Null mientras se pregunta.
  PermisoMedios? permiso;
  List<AlbumTelefono> albumes = const [];
  AlbumTelefono? album;
  final List<MedioTelefono> medios = [];
  bool cargando = false;
  bool hayMas = true;
  int _pagina = 0;
  bool _empezado = false;
  bool _cerrado = false;

  /// La lista de álbumes en lugar de las fotos (tocar «Galería ▾» arriba), con su portada (18 nov 2026: antes un menú
  /// que no se veía que bajaba, y parecía que faltaban carpetas).
  bool verAlbumes = false;

  /// En el orden en que se tocaron: es el número de su círculo y el orden en que salen.
  final List<MedioTelefono> elegidos = [];

  /// Armando los archivos para la vista previa (la foto achicada).
  bool preparando = false;

  /// Cuántas van preparadas de [aPreparar] («Preparando 37 de 200»): aparte, para no repintar la cuadrícula con cada una.
  final preparadas = ValueNotifier<int>(0);
  int aPreparar = 0;

  /// Se fue a los ajustes del teléfono a dar el permiso: al volver, se mira si lo dio.
  bool _enAjustes = false;

  bool get puedeVer => permiso == PermisoMedios.todo || permiso == PermisoMedios.parcial;

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  Future<void> empezar() async {
    if (_empezado) return;
    _empezado = true;
    await _preguntar(pedir: true);
  }

  /// «Dar permiso» otra vez (o mirar si lo dieron en los ajustes).
  Future<void> _preguntar({required bool pedir}) async {
    permiso = await fuente.permiso(audio: false, pedir: pedir);
    _avisar();
    if (puedeVer) await _cargarAlbumes();
  }

  /// «Dar permiso»: Android vuelve a preguntar. Si ya no pregunta, el aviso pasa a «Abrir ajustes» (14 nov 2026: antes
  /// saltaba a los ajustes también cuando la persona acababa de tocar «No permitir»).
  Future<void> pedirOtraVez() => _preguntar(pedir: true);

  /// «Abrir ajustes», cuando Android ya no pregunta.
  Future<void> abrirAjustes() async {
    _enAjustes = true;
    await fuente.abrirAjustes();
  }

  /// La app vuelve a verse: si se fue a los ajustes y allí dio el permiso, a cargar. Si no, sigue el aviso que había
  /// (sin pedirlo, Android no dice si todavía pregunta). Y si ya se veía la galería, se mira si hay algo nuevo (18 nov
  /// 2026: una foto tomada con la cámara del teléfono mientras la hoja seguía abierta no salía).
  Future<void> alVolver() async {
    if (_cerrado) return;
    if (!_enAjustes) {
      if (puedeVer && _empezado) await _ponerAlDia();
      return;
    }
    _enAjustes = false;
    final p = await fuente.permiso(audio: false, pedir: false);
    if (_cerrado || (p != PermisoMedios.todo && p != PermisoMedios.parcial)) return;
    permiso = p;
    _avisar();
    await _cargarAlbumes();
  }

  Future<void> _cargarAlbumes() async {
    albumes = await fuente.albumes();
    if (_cerrado) return;
    final antes = album;
    album = albumes.where((a) => a.id == antes?.id).firstOrNull ?? albumes.firstOrNull;
    await _desdeCero();
    await _portadas();
  }

  /// Las portadas y el orden por lo más reciente, después de pintar las fotos: tarda más que la lista sola.
  Future<void> _portadas() async {
    if (_cerrado || albumes.isEmpty) return;
    final con = await fuente.conPortadas(albumes);
    if (_cerrado || con.isEmpty) return;
    albumes = con;
    final actual = album;
    if (actual != null) album = con.where((a) => a.id == actual.id).firstOrNull ?? actual;
    _avisar();
  }

  /// De vuelta a la app con la hoja abierta: si el álbum que se ve cambió (más o menos fotos, otra la más nueva), se
  /// vuelve a leer desde arriba; lo marcado sigue marcado. Si no cambió nada, no se mueve.
  Future<void> _ponerAlDia() async {
    final nuevos = await fuente.albumes();
    if (_cerrado || nuevos.isEmpty) return;
    final actual = album;
    final mismo = nuevos.where((a) => a.id == actual?.id).firstOrNull;
    final primeroAntes = medios.firstOrNull?.id;
    var cambio = true;
    if (mismo != null && mismo.cuantos == actual?.cuantos) {
      final primera = await fuente.pagina(mismo, 0, 1);
      if (_cerrado) return;
      cambio = primera.firstOrNull?.id != primeroAntes;
    }
    albumes = nuevos;
    album = mismo ?? nuevos.first;
    if (cambio) {
      await _desdeCero();
    } else {
      _avisar();
    }
    await _portadas();
  }

  Future<void> _desdeCero() async {
    medios.clear();
    _pagina = 0;
    hayMas = album != null;
    cargando = false;
    _avisar();
    await masMedios();
  }

  Future<void> masMedios() async {
    final a = album;
    if (cargando || !hayMas || a == null) return;
    cargando = true;
    _avisar();
    final p = await fuente.pagina(a, _pagina, porPagina);
    if (_cerrado || album != a) return;
    _pagina++;
    final ya = {for (final m in medios) m.id};
    medios.addAll(p.where((m) => !ya.contains(m.id)));
    hayMas = p.length >= porPagina;
    cargando = false;
    _avisar();
  }

  /// Abre o cierra la lista de álbumes.
  void alternarAlbumes() {
    verAlbumes = !verAlbumes && albumes.length > 1;
    _avisar();
  }

  Future<void> elegirAlbum(AlbumTelefono a) async {
    verAlbumes = false;
    if (a.id == album?.id) {
      _avisar();
      return;
    }
    album = a;
    await _desdeCero();
  }

  /// Android 14 con acceso parcial: el selector del sistema para dar más fotos, y se vuelve a leer lo que se ve.
  Future<void> elegirMas() async {
    await fuente.elegirMas();
    await _preguntar(pedir: false);
  }

  int numeroDe(MedioTelefono m) => elegidos.indexWhere((x) => x.id == m.id) + 1;

  /// Marca o desmarca. False si ya iban [maximo].
  bool alternar(MedioTelefono m) {
    final i = elegidos.indexWhere((x) => x.id == m.id);
    if (i >= 0) {
      elegidos.removeAt(i);
    } else {
      if (elegidos.length >= maximo) return false;
      elegidos.add(m);
    }
    _avisar();
    return true;
  }

  /// Arma lo marcado para la vista previa (la foto achicada) y se lo da a [terminar], aunque entretanto se haya cambiado
  /// de pestaña (14 nov 2026: eso dejaba el botón girando para siempre y no mandaba nada). Las que no se pudieron leer
  /// van en [AdjuntarMedios.ilegibles]. Devuelve el aviso si no salió ninguna.
  ///
  /// Se preparan [paralelas] a la vez y salen en el orden en que se marcaron; [preparadas] dice cuántas van. Cada una
  /// lleva ya sus medidas (las de la foto achicada): la vista previa no tiene que volver a abrir 200 archivos.
  Future<String?> enviar(void Function(Adjuntado) terminar) async {
    if (preparando || elegidos.isEmpty) return null;
    final lista = List.of(elegidos);
    preparando = true;
    aPreparar = lista.length;
    preparadas.value = 0;
    _avisar();
    final listos = List<Elegido?>.filled(lista.length, null);
    var fallaron = 0;
    var siguiente = 0;
    Future<void> trabajar() async {
      // Con la hoja cerrada (se tocó fuera mientras se preparaban) no se sigue preparando.
      while (!_cerrado && siguiente < lista.length) {
        final i = siguiente++;
        final m = lista[i];
        final a = await fuente.paraEnviar(m);
        if (a == null) {
          fallaron++;
        } else {
          listos[i] = elegidoDe(m, a);
        }
        if (!_cerrado) preparadas.value++;
      }
    }

    try {
      await Future.wait([for (var k = 0; k < math.min(paralelas, lista.length); k++) trabajar()]);
    } finally {
      preparando = false;
      _avisar();
    }
    // Con la hoja cerrada ya no se manda nada.
    if (_cerrado) return null;
    final buenos = listos.whereType<Elegido>().toList();
    if (buenos.isEmpty) return 'No se pudieron leer del teléfono. Prueba con «Abrir la galería».';
    terminar(AdjuntarMedios(buenos, ilegibles: fallaron));
    return null;
  }

  /// Lo que va a la vista previa, con las medidas de la foto ya achicada a 1600 px por su lado mayor (un GIF y un video
  /// van tal cual).
  static Elegido elegidoDe(MedioTelefono m, ArchivoListo a) {
    final e = Elegido(ruta: a.ruta, nombre: a.nombre, mime: a.mime);
    if (!m.esVideo && a.mime.startsWith('image/') && m.ancho > 0 && m.alto > 0) {
      final escala = a.mime == 'image/gif' ? 1.0 : math.min(1.0, 1600 / math.max(m.ancho, m.alto));
      e
        ..ancho = math.max(1, (m.ancho * escala).round())
        ..alto = math.max(1, (m.alto * escala).round());
    }
    return e;
  }

  @override
  void dispose() {
    _cerrado = true;
    preparadas.dispose();
    super.dispose();
  }
}

/// «Galería ▾» de la cabecera con la hoja arriba: abre (y cierra) la lista de álbumes en lugar de las fotos. Hasta el
/// 18 nov 2026 era un menú que bajaba hasta el borde sin decir que seguía, y parecía que faltaban carpetas.
class TituloDeGaleria extends StatelessWidget {
  const TituloDeGaleria({super.key, required this.control});

  final GaleriaControl control;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: control,
      builder: (context, _) {
        final titulo = Text(control.album?.nombre ?? 'Galería',
            maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: pal.tinta));
        if (control.albumes.length < 2) return Align(alignment: Alignment.centerLeft, child: titulo);
        final abierta = control.verAlbumes;
        return Align(
          alignment: Alignment.centerLeft,
          child: Semantics(
            button: true,
            expanded: abierta,
            label: abierta ? 'Cerrar la lista de álbumes' : 'Elegir el álbum',
            excludeSemantics: true,
            child: InkWell(
              key: const ValueKey('galeria_albumes'),
              borderRadius: BorderRadius.circular(12),
              onTap: () {
                HapticFeedback.selectionClick();
                control.alternarAlbumes();
              },
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 10, 2, 10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(child: titulo),
                    // Abierta, la flecha mira arriba: tocar otra vez vuelve a las fotos.
                    AnimatedRotation(
                      turns: abierta ? 0.5 : 0,
                      duration: duracionAdjuntar(context, 200),
                      curve: tgSalida,
                      child: Icon(Icons.arrow_drop_down_rounded, color: pal.tinta),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// La lista de álbumes (18 nov 2026), como la galería del teléfono: la portada de cada uno (lo más nuevo), su nombre en
/// español y cuántos tiene; el que se ve, con su palomita. Lleva barra de desplazamiento: con muchos álbumes se nota
/// que sigue.
class ListaDeAlbumes extends StatelessWidget {
  const ListaDeAlbumes({super.key, required this.control, required this.scroll});

  final GaleriaControl control;
  final ScrollController scroll;

  @override
  Widget build(BuildContext context) {
    final albumes = control.albumes;
    final actual = control.album?.id;
    final lado = (52 * MediaQuery.devicePixelRatioOf(context)).clamp(120, 200).round();
    return TweenAnimationBuilder<double>(
      // Entra con un fundido corto: es la misma hoja, otra vista.
      tween: Tween(begin: 0, end: 1),
      duration: duracionAdjuntar(context, 160),
      curve: tgSalida,
      builder: (context, t, hijo) => Opacity(opacity: t, child: hijo),
      child: Scrollbar(
        controller: scroll,
        thumbVisibility: true,
        child: ListView.builder(
          key: const ValueKey('lista_albumes'),
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 84),
          itemCount: albumes.length,
          itemBuilder: (context, i) {
            final a = albumes[i];
            final portada = a.portada;
            return CeldaDeTarjeta(
              primera: i == 0,
              ultima: i == albumes.length - 1,
              child: _FilaAlbum(
                key: ValueKey('album_${a.id}'),
                album: a,
                imagen: portada == null ? null : control.fuente.miniatura(portada, lado: lado),
                elegido: a.id == actual,
                conRaya: i < albumes.length - 1,
                alTocar: () {
                  HapticFeedback.selectionClick();
                  control.elegirAlbum(a);
                },
              ),
            );
          },
        ),
      ),
    );
  }
}

class _FilaAlbum extends StatelessWidget {
  const _FilaAlbum({super.key, required this.album, required this.imagen, required this.elegido, required this.conRaya, required this.alTocar});

  final AlbumTelefono album;
  final ImageProvider? imagen;
  final bool elegido;
  final bool conRaya;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final img = imagen;
    final icono = album.esVideos
        ? Icons.videocam_outlined
        : album.esTodo
            ? Icons.photo_library_outlined
            : Icons.folder_outlined;
    final cuantos = cantidadLegible(album.cuantos);
    return Semantics(
      button: true,
      selected: elegido,
      label: '${album.nombre}, $cuantos',
      excludeSemantics: true,
      child: InkWell(
        onTap: alTocar,
        child: Padding(
          padding: const EdgeInsets.only(left: 12),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 52,
                  height: 52,
                  child: ColoredBox(
                    color: pal.superficie,
                    child: img == null
                        ? Icon(icono, color: pal.gris2, size: 24)
                        : Image(
                            image: img,
                            fit: BoxFit.cover,
                            gaplessPlayback: true,
                            errorBuilder: (context, e, s) => Icon(icono, color: pal.gris2, size: 24),
                          ),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Container(
                  constraints: const BoxConstraints(minHeight: 68),
                  padding: const EdgeInsets.only(right: 14),
                  decoration: BoxDecoration(border: conRaya ? Border(bottom: BorderSide(color: pal.rayaSuave, width: 0.6)) : null),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(album.nombre,
                                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: pal.tinta)),
                            const SizedBox(height: 2),
                            Text(cuantos,
                                style: TextStyle(fontSize: 13.5, color: pal.gris, fontFeatures: const [FontFeature.tabularFigures()])),
                          ],
                        ),
                      ),
                      if (elegido) Icon(Icons.check_rounded, color: legibleSobre(pal.tgAzulTexto, pal.tarjeta), size: 22),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}


/// La pestaña Galería, como la de Telegram: la cámara primero y las fotos y videos del teléfono en tres columnas, lo más
/// nuevo arriba; cada una con su círculo para marcarla (con el número de orden), los videos con su duración, y al
/// deslizar, el mes que se ve. Lo marcado va a la vista previa de siempre.
class PestanaGaleria extends StatefulWidget {
  const PestanaGaleria({super.key, required this.control, required this.scroll, required this.terminar});

  final GaleriaControl control;
  final ScrollController scroll;
  final void Function(Adjuntado) terminar;

  @override
  State<PestanaGaleria> createState() => _PestanaGaleriaState();
}

class _PestanaGaleriaState extends State<PestanaGaleria> {
  GaleriaControl get c => widget.control;

  String _mes = '';
  bool _verMes = false;
  Timer? _ocultarMes;
  bool _pidiendoMas = false;

  @override
  void initState() {
    super.initState();
    unawaited(c.empezar());
  }

  @override
  void dispose() {
    _ocultarMes?.cancel();
    super.dispose();
  }

  /// El mes de la primera fila a la vista, para la pastilla que flota al deslizar.
  bool _alDeslizar(ScrollNotification n, double celda, double antes) {
    if (n.metrics.axis != Axis.vertical || c.medios.length < 12) return false;
    if (n is ScrollUpdateNotification) {
      final fila = ((n.metrics.pixels - antes) / (celda + 2)).floor().clamp(0, 1 << 20);
      final i = (fila * 3 - 1).clamp(0, c.medios.length - 1);
      final mes = mesYAnio(c.medios[i].fecha);
      final ver = n.metrics.pixels > 4;
      _ocultarMes?.cancel();
      if (mes != _mes || ver != _verMes) {
        setState(() {
          _mes = mes;
          _verMes = ver;
        });
      }
    } else if (n is ScrollEndNotification) {
      _ocultarMes?.cancel();
      _ocultarMes = Timer(const Duration(milliseconds: 900), () {
        if (mounted) setState(() => _verMes = false);
      });
    }
    return false;
  }

  void _quizaMas(int i) {
    if (_pidiendoMas || !c.hayMas || c.cargando || i < c.medios.length - 24) return;
    _pidiendoMas = true;
    // Fuera del build: pedir más avisa a la pantalla.
    scheduleMicrotask(() async {
      await c.masMedios();
      _pidiendoMas = false;
    });
  }

  void _tocar(MedioTelefono m) {
    HapticFeedback.selectionClick();
    if (!c.alternar(m)) avisoAdjuntar(context, 'Puedes mandar hasta ${cantidadLegible(GaleriaControl.maximo)} a la vez.');
  }

  Future<void> _enviar() async {
    final error = await c.enviar(widget.terminar);
    if (error != null && mounted) avisoAdjuntar(context, error);
  }

  /// La galería del sistema (lo de antes de la hoja): sirve sin permiso y con acceso parcial.
  Future<void> _galeriaDelSistema() async {
    try {
      final xs = await SelectoresDelSistema.instancia.fotosYVideos();
      if (!mounted || xs.isEmpty) return;
      widget.terminar(AdjuntarMedios([for (final x in xs) Elegido(ruta: x.ruta, nombre: x.nombre, mime: x.mime)]));
    } on PlatformException {
      if (mounted) avisoAdjuntar(context, 'No se pudo abrir la galería.');
    }
  }

  Widget? _aviso() {
    final abrir = TextButton(onPressed: _galeriaDelSistema, child: const Text('Abrir la galería'));
    switch (c.permiso) {
      case null:
        return null;
      case PermisoMedios.parcial:
        return AvisoAdjuntar(
          icono: Icons.photo_library_outlined,
          titulo: 'Ves solo las fotos que elegiste',
          texto: 'Android deja ver aquí solo las que le diste a GHM Chat. Puedes darle más, o buscar en la galería del teléfono.',
          acciones: [FilledButton(onPressed: c.elegirMas, child: const Text('Elegir más')), abrir],
        );
      case PermisoMedios.denegado:
        return AvisoAdjuntar(
          icono: Icons.no_photography_outlined,
          titulo: 'La app no puede ver tus fotos',
          texto: 'Dale permiso a GHM Chat para ver aquí tus fotos y videos, o elígelos con la galería del teléfono.',
          acciones: [FilledButton(onPressed: c.pedirOtraVez, child: const Text('Dar permiso')), abrir],
        );
      case PermisoMedios.denegadoSiempre:
        return AvisoAdjuntar(
          icono: Icons.no_photography_outlined,
          titulo: 'La app no puede ver tus fotos',
          texto: 'Android ya no lo pregunta: dale el permiso de fotos y videos a GHM Chat en los ajustes del teléfono, o elígelos con la galería del teléfono.',
          acciones: [FilledButton(onPressed: c.abrirAjustes, child: const Text('Abrir ajustes')), abrir],
        );
      case PermisoMedios.sinServicio:
        return AvisoAdjuntar(
          icono: Icons.photo_library_outlined,
          titulo: 'No se pudo leer la galería',
          texto: 'Elige las fotos y los videos con la galería del teléfono.',
          acciones: [abrir],
        );
      case PermisoMedios.todo:
        if (c.album != null && c.medios.isEmpty && !c.cargando && !c.hayMas) {
          return AvisoAdjuntar(
            icono: Icons.photo_library_outlined,
            titulo: 'No hay fotos ni videos',
            texto: 'En el teléfono no hay fotos ni videos que mandar todavía.',
            acciones: [abrir],
          );
        }
        return null;
    }
  }

  /// Desde cuántas fotos se dice «Preparando N de M» junto al botón: con pocas tarda un momento y basta su rueda.
  static const _conAviso = 10;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) => PopScope(
        // Con la lista de álbumes abierta, «atrás» (el del teléfono o la ← de arriba) vuelve a las fotos.
        canPop: !c.verAlbumes,
        onPopInvokedWithResult: (hecho, _) {
          if (!hecho && c.verAlbumes) c.alternarAlbumes();
        },
        child: Stack(
          children: [
            // Sin cruzar las dos listas: las dos usarían el mismo desplazamiento de la hoja a la vez.
            if (c.verAlbumes) ListaDeAlbumes(control: c, scroll: widget.scroll) else _fotos(context),
            if (c.preparando && c.aPreparar >= _conAviso)
              Positioned(
                right: 16 + 56 + 10,
                bottom: 22,
                child: ValueListenableBuilder<int>(
                  valueListenable: c.preparadas,
                  builder: (context, n, _) => AvisoPreparando(hechas: n, total: c.aPreparar),
                ),
              ),
            Positioned(
              right: 16,
              bottom: 14,
              child: BotonEnviarAdjuntos(cuantos: c.elegidos.length, ocupado: c.preparando, alTocar: _enviar),
            ),
          ],
        ),
      ),
    );
  }

  Widget _fotos(BuildContext context) {
    final ancho = MediaQuery.sizeOf(context).width;
    final celda = (ancho - 4) / 3;
    final aviso = _aviso();
    final medios = c.puedeVer ? c.medios : const <MedioTelefono>[];
    return Stack(
      children: [
        NotificationListener<ScrollNotification>(
          onNotification: (n) => _alDeslizar(n, celda, aviso == null ? 0 : 150),
          child: CustomScrollView(
            controller: widget.scroll,
            slivers: [
              if (aviso != null) SliverToBoxAdapter(child: aviso),
              SliverGrid(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: 2, crossAxisSpacing: 2),
                delegate: SliverChildBuilderDelegate(
                  (context, i) {
                    if (i == 0) {
                      return _CeldaCamara(
                        alFoto: () => widget.terminar(const AdjuntarFoto()),
                        alVideo: () => widget.terminar(const AdjuntarVideo()),
                      );
                    }
                    final m = medios[i - 1];
                    _quizaMas(i - 1);
                    return _CeldaMedio(
                      key: ValueKey('medio_${m.id}'),
                      medio: m,
                      imagen: c.fuente.miniatura(m, lado: (celda * MediaQuery.devicePixelRatioOf(context)).clamp(120, 360).round()),
                      numero: c.numeroDe(m),
                      alTocar: () => _tocar(m),
                    );
                  },
                  childCount: 1 + medios.length,
                ),
              ),
              if (c.cargando && c.puedeVer)
                const SliverToBoxAdapter(
                  child: Padding(padding: EdgeInsets.all(16), child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4)))),
                ),
              if (c.permiso == null)
                const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))),
              // Que lo último no quede debajo del botón de enviar.
              const SliverToBoxAdapter(child: SizedBox(height: 84)),
            ],
          ),
        ),
        // El mes de lo que se ve, mientras se desliza.
        Positioned(
          top: 10,
          left: 0,
          right: 0,
          child: IgnorePointer(
            child: Center(
              child: AnimatedOpacity(
                opacity: _verMes && _mes.isNotEmpty ? 1 : 0,
                duration: duracionAdjuntar(context, 180),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  decoration: BoxDecoration(color: const Color(0x99000000), borderRadius: BorderRadius.circular(14)),
                  child: Text(_mes, style: const TextStyle(fontFamily: 'Inter', fontSize: 13.5, fontWeight: FontWeight.w600, color: Colors.white)),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// La primera celda: arriba la cámara de fotos y, abajo, grabar un video (dos toques claros, cada uno de 48 dp o más).
class _CeldaCamara extends StatelessWidget {
  const _CeldaCamara({required this.alFoto, required this.alVideo});

  final VoidCallback alFoto;
  final VoidCallback alVideo;

  @override
  Widget build(BuildContext context) {
    const blanco = TextStyle(fontFamily: 'Inter', fontSize: 12.5, fontWeight: FontWeight.w600, color: Colors.white);
    return Material(
      color: const Color(0xFF1F2328),
      child: Column(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              label: 'Tomar una foto',
              excludeSemantics: true,
              child: InkWell(
                key: const ValueKey('galeria_foto'),
                onTap: alFoto,
                child: const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [Icon(Icons.photo_camera_rounded, color: Colors.white, size: 30), SizedBox(height: 4), Text('Foto', style: blanco)],
                  ),
                ),
              ),
            ),
          ),
          const Divider(height: 1, thickness: 1, color: Color(0x33FFFFFF)),
          Semantics(
            button: true,
            label: 'Grabar un video',
            excludeSemantics: true,
            child: InkWell(
              key: const ValueKey('galeria_video'),
              onTap: alVideo,
              child: const SizedBox(
                height: 48,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [Icon(Icons.videocam_rounded, color: Color(0xFFFF6B6B), size: 20), SizedBox(width: 6), Text('Video', style: blanco)],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CeldaMedio extends StatelessWidget {
  const _CeldaMedio({super.key, required this.medio, required this.imagen, required this.numero, required this.alTocar});

  final MedioTelefono medio;
  final ImageProvider? imagen;
  final int numero;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final img = imagen;
    final elegido = numero > 0;
    final d = duracionAdjuntar(context, 160);
    return Semantics(
      button: true,
      selected: elegido,
      label: '${medio.esVideo ? 'Video de ${medio.duracionLegible}' : 'Foto'}, ${separadorDeDia(medio.fecha).toLowerCase()}',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: alTocar,
        child: ColoredBox(
          color: elegido ? pal.seleccion : pal.superficie,
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Marcada, la foto se encoge un poco y deja ver el fondo, como Telegram.
              AnimatedScale(
                scale: elegido ? 0.86 : 1,
                duration: d,
                curve: Curves.easeOutCubic,
                child: img == null
                    ? Icon(medio.esVideo ? Icons.videocam_outlined : Icons.image_outlined, color: pal.gris2)
                    : Image(
                        image: img,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                        errorBuilder: (context, e, s) => Icon(Icons.broken_image_outlined, color: pal.gris2),
                        frameBuilder: (context, hijo, cuadro, sincrono) =>
                            sincrono ? hijo : AnimatedOpacity(opacity: cuadro == null ? 0 : 1, duration: d, child: hijo),
                      ),
              ),
              if (medio.esVideo)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(6, 10, 6, 4),
                    decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0x8C000000)])),
                    child: Row(
                      children: [
                        const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 16),
                        Text(medio.duracionLegible, style: const TextStyle(fontFamily: 'Inter', fontSize: 12, fontWeight: FontWeight.w600, color: Colors.white)),
                      ],
                    ),
                  ),
                ),
              Positioned(
                top: 0,
                right: 0,
                child: SizedBox(width: 48, height: 48, child: Align(alignment: const Alignment(0.55, -0.55), child: CirculoElegido(numero: numero))),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
