import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart';

import '../api/medios_telefono.dart';
import '../modelos/mensaje.dart';
import 'adjuntar.dart';
import 'apariencia.dart';
import 'texto_con_formato.dart';

/// Lo de «Música» mientras la hoja está abierta: las canciones del teléfono, lo marcado y la que suena.
class MusicaControl extends ChangeNotifier {
  MusicaControl(this.fuente);

  final FuenteDeMedios fuente;

  /// Las pruebas ponen el suyo: el de verdad pide el reproductor de Android.
  @visibleForTesting
  static AudioPlayer Function()? crearReproductor;

  PermisoMedios? permiso;
  List<MedioTelefono> canciones = const [];
  bool cargando = true;
  String filtro = '';
  final List<MedioTelefono> elegidos = [];

  /// La que suena (su id), o null.
  String? sonando;
  bool preparando = false;
  AudioPlayer? _jugador;
  StreamSubscription<PlayerState>? _estado;
  bool _empezado = false;
  bool _cerrado = false;
  bool _enAjustes = false;

  /// Sube con cada ▶ y con cada parada (otra pestaña, enviar, la hoja cerrada): un ▶ que todavía cargaba cuando se paró
  /// ya no suena (14 nov 2026: sonaba en otra pestaña, o con la hoja cerrada y sin nadie que lo liberara).
  int _turno = 0;

  /// Lo de buscar de cada canción (título y carpeta, sin acentos), de una vez: no en cada letra.
  List<String> _claves = const [];
  List<MedioTelefono>? _clavesDe;

  bool get puedeVer => permiso == PermisoMedios.todo || permiso == PermisoMedios.parcial;

  void _avisar() {
    if (!_cerrado) notifyListeners();
  }

  Future<void> empezar() async {
    if (_empezado) return;
    _empezado = true;
    await _preguntar(pedir: true);
  }

  Future<void> _preguntar({required bool pedir}) async {
    cargando = true;
    _avisar();
    permiso = await fuente.permiso(audio: true, pedir: pedir);
    if (puedeVer) canciones = await fuente.musica();
    cargando = false;
    _avisar();
  }

  /// «Dar permiso»: Android vuelve a preguntar; si ya no pregunta, el aviso pasa a «Abrir ajustes».
  Future<void> pedirOtraVez() => _preguntar(pedir: true);

  /// «Abrir ajustes», cuando Android ya no pregunta.
  Future<void> abrirAjustes() async {
    _enAjustes = true;
    await fuente.abrirAjustes();
  }

  /// De vuelta de los ajustes: si allí dio el permiso, a cargar; si no, sigue el aviso que había.
  Future<void> alVolver() async {
    if (!_enAjustes || _cerrado) return;
    _enAjustes = false;
    final p = await fuente.permiso(audio: true, pedir: false);
    if (_cerrado || (p != PermisoMedios.todo && p != PermisoMedios.parcial)) return;
    await _preguntar(pedir: false);
  }

  /// Las que encajan con lo escrito (título o carpeta, sin acentos).
  List<MedioTelefono> get visibles {
    final q = normalNombre(filtro);
    if (q.isEmpty) return canciones;
    if (!identical(_clavesDe, canciones)) {
      _clavesDe = canciones;
      _claves = [for (final c in canciones) '${normalNombre(c.titulo)}\n${normalNombre(c.carpeta)}'];
    }
    return [for (var i = 0; i < canciones.length; i++) if (_claves[i].contains(q)) canciones[i]];
  }

  void buscar(String q) {
    filtro = q;
    _avisar();
  }

  bool elegida(MedioTelefono m) => elegidos.any((x) => x.id == m.id);

  void alternar(MedioTelefono m) {
    final i = elegidos.indexWhere((x) => x.id == m.id);
    if (i >= 0) {
      elegidos.removeAt(i);
    } else {
      elegidos.add(m);
    }
    _avisar();
  }

  /// ▶ la escucha ahí mismo; otra vez, la pausa. Null si sonó (o si se paró mientras cargaba); si no, por qué.
  Future<String?> tocar(MedioTelefono m) async {
    if (sonando == m.id) {
      parar();
      return null;
    }
    final turno = ++_turno;
    // Después de cada espera: si entretanto se paró (otra pestaña, otra canción, la hoja cerrada), no suena.
    bool sigue() => turno == _turno && !_cerrado;
    final a = await fuente.original(m);
    if (!sigue()) return null;
    if (a == null) return 'No se pudo leer «${m.titulo}».';
    try {
      final j = _jugador ??= (crearReproductor ?? AudioPlayer.new)();
      _estado ??= j.playerStateStream.listen((s) {
        if (s.processingState == ProcessingState.completed && sonando != null) {
          sonando = null;
          _avisar();
        }
      });
      await j.stop();
      if (!sigue()) return null;
      await j.setFilePath(a.ruta);
      if (!sigue()) return null;
      sonando = m.id;
      _avisar();
      unawaited(j.play().catchError((Object _) {}));
      return null;
    } catch (_) {
      if (!sigue()) return null;
      sonando = null;
      _avisar();
      return 'No se pudo reproducir «${m.titulo}».';
    }
  }

  void parar() {
    _turno++;
    if (sonando == null) return;
    sonando = null;
    unawaited(_jugador?.pause().catchError((Object _) {}));
    _avisar();
  }

  /// Junta lo marcado y se lo da a [terminar] como audio (`como_audio=1`: el servidor lo guarda como audio aunque `finfo`
  /// diga `video/mp4`, y acepta FLAC, AMR y 3GP), aunque entretanto se haya cambiado de pestaña. Las que ya no se
  /// pudieron leer van en [AdjuntarArchivos.ilegibles] (14 nov 2026: antes se perdían sin decir nada). Devuelve el aviso
  /// si no salió ninguna.
  Future<String?> enviar(void Function(Adjuntado) terminar) async {
    if (preparando || elegidos.isEmpty) return null;
    preparando = true;
    parar();
    _avisar();
    final lista = <EnvioArchivo>[];
    var fallaron = 0;
    try {
      for (final m in List.of(elegidos)) {
        final a = await fuente.original(m);
        if (a == null) {
          fallaron++;
        } else {
          lista.add(EnvioArchivo(ruta: a.ruta, nombre: a.nombre, mime: a.mime.startsWith('audio/') ? a.mime : mimeDeNombre(a.nombre), comoAudio: true));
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
    _turno++;
    _estado?.cancel();
    final j = _jugador;
    if (j != null) unawaited(j.dispose().catchError((Object _) {}));
    super.dispose();
  }
}

/// La pestaña Música, como la de Telegram: «Buscar música» y las canciones del teléfono con su botón ▶ (se escucha ahí
/// mismo), el título y «carpeta · 03:09»; mientras carga, filas grises. Tocar la fila la marca, y se mandan las marcadas
/// como audio.
class PestanaMusica extends StatefulWidget {
  const PestanaMusica({super.key, required this.control, required this.scroll, required this.terminar, required this.expandir});

  final MusicaControl control;
  final ScrollController scroll;
  final void Function(Adjuntado) terminar;
  final VoidCallback expandir;

  @override
  State<PestanaMusica> createState() => _PestanaMusicaState();
}

class _PestanaMusicaState extends State<PestanaMusica> {
  MusicaControl get c => widget.control;

  @override
  void initState() {
    super.initState();
    unawaited(c.empezar());
  }

  Future<void> _tocar(MedioTelefono m) async {
    final error = await c.tocar(m);
    if (error != null && mounted) avisoAdjuntar(context, error);
  }

  Future<void> _enviar() async {
    final error = await c.enviar(widget.terminar);
    if (error != null && mounted) avisoAdjuntar(context, error);
  }

  Future<void> _delSistema() async {
    try {
      final xs = await SelectoresDelSistema.instancia.audios();
      if (!mounted || xs.isEmpty) return;
      widget.terminar(AdjuntarArchivos([for (final x in xs) EnvioArchivo(ruta: x.ruta, nombre: x.nombre, mime: x.mime, comoAudio: true)]));
    } on PlatformException {
      if (mounted) avisoAdjuntar(context, 'No se pudo abrir el selector de archivos.');
    }
  }

  Widget? _aviso() {
    final elegir = TextButton(onPressed: _delSistema, child: const Text('Elegir un audio'));
    if (c.permiso == PermisoMedios.denegado) {
      return AvisoAdjuntar(
        icono: Icons.music_off_rounded,
        titulo: 'La app no puede ver tu música',
        texto: 'Dale permiso a GHM Chat para ver aquí tus canciones y audios, o elige uno con el selector del teléfono.',
        acciones: [FilledButton(onPressed: c.pedirOtraVez, child: const Text('Dar permiso')), elegir],
      );
    }
    if (c.permiso == PermisoMedios.denegadoSiempre) {
      return AvisoAdjuntar(
        icono: Icons.music_off_rounded,
        titulo: 'La app no puede ver tu música',
        texto: 'Android ya no lo pregunta: dale el permiso de música y audio a GHM Chat en los ajustes del teléfono, o elige uno con el selector del teléfono.',
        acciones: [FilledButton(onPressed: c.abrirAjustes, child: const Text('Abrir ajustes')), elegir],
      );
    }
    if (c.permiso == PermisoMedios.sinServicio) {
      return AvisoAdjuntar(icono: Icons.library_music_outlined, titulo: 'No se pudo leer la música', texto: 'Elige el audio con el selector del teléfono.', acciones: [elegir]);
    }
    if (!c.cargando && c.puedeVer && c.canciones.isEmpty) {
      return AvisoAdjuntar(icono: Icons.library_music_outlined, titulo: 'No hay música en el teléfono', texto: 'Puedes buscar un audio con el selector del teléfono.', acciones: [elegir]);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final aviso = _aviso();
        final lista = c.visibles;
        final conLista = !c.cargando && c.puedeVer && c.canciones.isNotEmpty;
        return Stack(
          children: [
            CustomScrollView(
              controller: widget.scroll,
              slivers: [
                // Nace con lo que se filtra: al volver a la pestaña, lo escrito sigue ahí.
                SliverToBoxAdapter(child: BuscadorAdjuntar(pista: 'Buscar música', inicial: c.filtro, alCambiar: c.buscar, alTocar: widget.expandir)),
                if (aviso != null) SliverToBoxAdapter(child: aviso),
                if (c.cargando)
                  SliverToBoxAdapter(
                    child: TarjetaAdjuntar(margen: const EdgeInsets.fromLTRB(8, 6, 8, 0), children: [for (var i = 0; i < 4; i++) const FilaEsqueleto()]),
                  ),
                if (conLista && lista.isEmpty)
                  SliverToBoxAdapter(
                    child: TarjetaAdjuntar(
                      margen: const EdgeInsets.fromLTRB(8, 6, 8, 0),
                      children: [
                        Padding(padding: const EdgeInsets.all(18), child: Text('Ninguna con ese nombre.', textAlign: TextAlign.center, style: TextStyle(color: pal.gris))),
                      ],
                    ),
                  ),
                // Hasta 1000 canciones: una fila por canción, armada solo cuando se ve (y en cada letra del buscador,
                // solo las que se ven).
                if (conLista && lista.isNotEmpty)
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
                    sliver: SliverList.builder(
                      itemCount: lista.length,
                      itemBuilder: (context, i) {
                        final m = lista[i];
                        return CeldaDeTarjeta(
                          key: ValueKey('cancion_${m.id}'),
                          primera: i == 0,
                          ultima: i == lista.length - 1,
                          child: _FilaCancion(
                            cancion: m,
                            elegida: c.elegida(m),
                            sonando: c.sonando == m.id,
                            alTocar: () {
                              HapticFeedback.selectionClick();
                              c.alternar(m);
                            },
                            alEscuchar: () => _tocar(m),
                          ),
                        );
                      },
                    ),
                  ),
                const SliverToBoxAdapter(child: SizedBox(height: 84)),
              ],
            ),
            Positioned(right: 16, bottom: 14, child: BotonEnviarAdjuntos(cuantos: c.elegidos.length, ocupado: c.preparando, alTocar: _enviar)),
          ],
        );
      },
    );
  }
}

class _FilaCancion extends StatelessWidget {
  const _FilaCancion({required this.cancion, required this.elegida, required this.sonando, required this.alTocar, required this.alEscuchar});

  final MedioTelefono cancion;
  final bool elegida;
  final bool sonando;
  final VoidCallback alTocar;
  final VoidCallback alEscuchar;

  @override
  Widget build(BuildContext context) {
    final m = cancion;
    final linea = [if (m.carpeta.isNotEmpty) m.carpeta, if (m.duracion > Duration.zero) _minutos(m.duracion)].join(' · ');
    return Semantics(
      selected: elegida,
      child: InkWell(
        onTap: alTocar,
        child: Container(
          color: elegida ? pal.seleccion : null,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          child: Row(
            children: [
              SizedBox(
                width: 48,
                height: 48,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: Material(
                        color: pal.tgAzul,
                        shape: const CircleBorder(),
                        child: IconButton(
                          tooltip: sonando ? 'Pausar' : 'Escuchar',
                          onPressed: alEscuchar,
                          icon: Icon(sonando ? Icons.pause_rounded : Icons.play_arrow_rounded, color: Colors.white, size: 26),
                        ),
                      ),
                    ),
                    if (elegida) const Positioned(right: -3, bottom: -3, child: CirculoElegido(numero: 1, conNumero: false)),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(m.titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: pal.tinta)),
                    if (linea.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(linea, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: pal.gris)),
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

  /// «03:09», como Telegram.
  static String _minutos(Duration d) {
    final s = d.inSeconds;
    final h = s ~/ 3600;
    final m = ((s % 3600) ~/ 60).toString().padLeft(2, '0');
    final r = (s % 60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$r' : '$m:$r';
  }
}
