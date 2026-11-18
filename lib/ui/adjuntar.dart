import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/archivos.dart';
import '../api/medios_telefono.dart';
import '../api/ubicador.dart';
import '../modelos/mensaje.dart';
import '../pantallas/enviar_media.dart';
import 'adjuntar_archivo.dart';
import 'adjuntar_contacto.dart';
import 'adjuntar_galeria.dart';
import 'adjuntar_musica.dart';
import 'adjuntar_ubicacion.dart';
import 'apariencia.dart';
import 'tema.dart';

// ── Lo que sale de la hoja ───────────────────────────────────────────────────────────────────────────────────────────

/// Lo que se eligió en 📎. La conversación lo manda por su camino de siempre (la vista previa, `enviarArchivos`,
/// `enviarContacto`, `enviarUbicacion`): la hoja solo elige.
sealed class Adjuntado {
  const Adjuntado();
}

/// Fotos y videos de la galería: van a la vista previa (pie y editor), como antes.
class AdjuntarMedios extends Adjuntado {
  const AdjuntarMedios(this.elegidos, {this.ilegibles = 0});

  final List<Elegido> elegidos;

  /// Las marcadas que ya no se pudieron leer del teléfono (se borraron después de cargar la lista): las dice el chat,
  /// porque la hoja se cierra y se llevaría su aviso (14 nov 2026).
  final int ilegibles;
}

/// La celda de la cámara: la foto con la cámara de la app.
class AdjuntarFoto extends Adjuntado {
  const AdjuntarFoto();
}

/// La celda de la cámara: grabar un video.
class AdjuntarVideo extends Adjuntado {
  const AdjuntarVideo();
}

/// Archivos y audios, que salen directo (un documento original lleva `comoDocumento`; uno de «Música», `comoAudio`).
class AdjuntarArchivos extends Adjuntado {
  const AdjuntarArchivos(this.lista, {this.ilegibles = 0});

  final List<EnvioArchivo> lista;

  /// Los marcados que ya no se pudieron leer del teléfono: los dice el chat (como en [AdjuntarMedios]).
  final int ilegibles;
}

/// «Uno no se pudo leer del teléfono.» (o «Una», de las fotos), o null si se leyeron todos.
String? avisoDeIlegibles(int cuantos, {bool fotos = false}) {
  if (cuantos <= 0) return null;
  if (cuantos == 1) return '${fotos ? 'Una' : 'Uno'} no se pudo leer del teléfono.';
  return '$cuantos no se pudieron leer del teléfono.';
}

/// La ficha de un compañero (lo que devuelve `ajax/buscar_contactos`).
class AdjuntarContacto extends Adjuntado {
  const AdjuntarContacto(this.persona);

  final Map<String, dynamic> persona;
}

/// Un punto ([minutos] null) o la ubicación en tiempo real por 15, 60 o 480 minutos.
class AdjuntarUbicacion extends Adjuntado {
  const AdjuntarUbicacion({required this.lat, required this.lng, this.precision, this.direccion = '', this.minutos});

  final double lat;
  final double lng;
  final double? precision;
  final String direccion;
  final int? minutos;
}

// ── La hoja ──────────────────────────────────────────────────────────────────────────────────────────────────────────

/// Las pestañas de abajo, en el orden de Telegram (sin «Artículo» ni «Lista»).
enum PestanaAdjuntar {
  galeria('Galería', Icons.photo_outlined, Icons.photo_rounded, 'Galería'),
  archivo('Archivo', Icons.insert_drive_file_outlined, Icons.insert_drive_file_rounded, 'Elige un archivo'),
  ubicacion('Ubicación', Icons.location_on_outlined, Icons.location_on_rounded, 'Ubicación'),
  contacto('Contacto', Icons.account_circle_outlined, Icons.account_circle_rounded, 'Compartir contacto'),
  musica('Música', Icons.play_circle_outline_rounded, Icons.play_circle_rounded, 'Música');

  const PestanaAdjuntar(this.nombre, this.icono, this.iconoElegido, this.titulo);

  final String nombre;
  final IconData icono;
  final IconData iconoElegido;

  /// Lo que dice la cabecera con la hoja arriba.
  final String titulo;
}

/// 📎 como Telegram (14 nov 2026, el video del usuario): una hoja sobre el chat, que abre a media altura y se arrastra
/// hasta arriba (entonces lleva ← y el título), con las pestañas abajo: Galería · Archivo · Ubicación · Contacto · Música.
/// Un rol sin `chat.send_media` ([puedeArchivos] falso) ve solo Ubicación y Contacto. Devuelve lo elegido; null si se
/// cerró sin elegir.
Future<Adjuntado?> mostrarHojaAdjuntar(
  BuildContext context, {
  required bool puedeArchivos,
  required bool ubicacionEnVivo,
  required Future<List<Map<String, dynamic>>> Function(String busqueda) buscarContactos,
  required String destino,
  Archivos? archivos,
}) {
  // La hoja va hasta arriba, por debajo de la barra del teléfono: su cabecera necesita saber cuánto mide.
  final arriba = MediaQuery.paddingOf(context).top;
  return showModalBottomSheet<Adjuntado>(
    context: context,
    isScrollControlled: true,
    useSafeArea: false,
    enableDrag: false,
    showDragHandle: false,
    elevation: 0,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0x80000000),
    builder: (_) => HojaAdjuntar(
      puedeArchivos: puedeArchivos,
      ubicacionEnVivo: ubicacionEnVivo,
      buscarContactos: buscarContactos,
      destino: destino,
      archivos: archivos,
      altoBarraSuperior: arriba,
    ),
  );
}

class HojaAdjuntar extends StatefulWidget {
  const HojaAdjuntar({
    super.key,
    required this.puedeArchivos,
    required this.ubicacionEnVivo,
    required this.buscarContactos,
    required this.destino,
    this.archivos,
    this.altoBarraSuperior = 0,
  });

  final bool puedeArchivos;
  final bool ubicacionEnVivo;
  final Future<List<Map<String, dynamic>>> Function(String busqueda) buscarContactos;
  final String destino;
  final Archivos? archivos;
  final double altoBarraSuperior;

  @override
  State<HojaAdjuntar> createState() => _HojaAdjuntarState();
}

class _HojaAdjuntarState extends State<HojaAdjuntar> with WidgetsBindingObserver {
  /// A media altura (la de Telegram) y, más abajo de [_minimo], se cierra.
  static const _media = alturaMediaDeLaHoja;
  static const _minimo = 0.3;

  final _hoja = DraggableScrollableController();
  late final List<PestanaAdjuntar> _pestanas =
      widget.puedeArchivos ? PestanaAdjuntar.values : const [PestanaAdjuntar.ubicacion, PestanaAdjuntar.contacto];
  late PestanaAdjuntar _pestana = _pestanas.first;
  bool _arriba = false;

  // Lo de cada pestaña vive aquí: al cambiar de pestaña y volver, sigue lo elegido.
  late final _galeria = GaleriaControl(FuenteDeMedios.instancia);
  late final _archivo = ArchivoControl(fuente: FuenteDeMedios.instancia, archivos: widget.archivos);
  late final _ubicacion = UbicacionControl(ubicador: Ubicador.instancia, geo: Geocodificador.instancia);
  late final _musica = MusicaControl(FuenteDeMedios.instancia);

  @override
  void initState() {
    super.initState();
    _hoja.addListener(_alMoverHoja);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState estado) {
    if (estado != AppLifecycleState.resumed) return;
    // De vuelta de los ajustes del teléfono («Abrir ajustes»): si ya dieron el permiso, la pestaña carga sola.
    unawaited(_galeria.alVolver());
    unawaited(_archivo.alVolver());
    unawaited(_musica.alVolver());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hoja.removeListener(_alMoverHoja);
    _hoja.dispose();
    _galeria.dispose();
    _archivo.dispose();
    _ubicacion.dispose();
    _musica.dispose();
    super.dispose();
  }

  void _alMoverHoja() {
    if (!_hoja.isAttached) return;
    final arriba = _hoja.size > 0.97;
    if (arriba != _arriba) setState(() => _arriba = arriba);
  }

  Duration _duracion([int ms = 220]) => (MediaQuery.maybeDisableAnimationsOf(context) ?? false) ? Duration.zero : Duration(milliseconds: ms);

  void _irA(double tamano) {
    if (!_hoja.isAttached) return;
    final d = _duracion();
    if (d == Duration.zero) {
      _hoja.jumpTo(tamano);
    } else {
      _hoja.animateTo(tamano, duration: d, curve: tgSalida);
    }
  }

  /// Una búsqueda (contactos, música) sube la hoja entera, como Telegram: con el teclado no quedaría sitio.
  void _expandir() => _irA(1);

  /// Solo mientras la hoja es lo de arriba: si ya se está cerrando (la cerró la propia hoja al llegar al mínimo, o se tocó
  /// fuera mientras se preparaban las fotos), otro `pop` se llevaría la pantalla del chat.
  bool get _arribaDelTodo => mounted && (ModalRoute.of(context)?.isCurrent ?? false);

  void _terminar(Adjuntado r) {
    if (_arribaDelTodo) Navigator.of(context).pop(r);
  }

  void _elegirPestana(PestanaAdjuntar p) {
    if (p == _pestana) return;
    HapticFeedback.selectionClick();
    _musica.parar();
    setState(() => _pestana = p);
  }

  // El asa: arrastrarla sube o baja la hoja; soltarla la deja a media altura, arriba, o la cierra.
  void _alArrastrar(DragUpdateDetails d) {
    if (!_hoja.isAttached) return;
    final alto = MediaQuery.sizeOf(context).height;
    _hoja.jumpTo((_hoja.size - (d.primaryDelta ?? 0) / alto).clamp(_minimo, 1.0));
  }

  /// Cerrar del todo (tocar fuera, arrastrarla abajo): también desde dentro de «GHM Chat», donde «atrás» solo vuelve a
  /// «Archivo».
  void _cerrar() {
    if (_arribaDelTodo) Navigator.of(context).pop();
  }

  void _alSoltar(DragEndDetails d) {
    if (!_hoja.isAttached) return;
    final v = d.primaryVelocity ?? 0;
    final t = _hoja.size;
    if ((v > 900 && t < _media + 0.05) || t <= _minimo + 0.04) {
      _cerrar();
    } else if (v < -600 || t > (_media + 1) / 2) {
      _irA(1);
    } else {
      _irA(_media);
    }
  }

  @override
  Widget build(BuildContext context) {
    final teclado = MediaQuery.viewInsetsOf(context).bottom;
    // Su propio ScaffoldMessenger: los avisos de la hoja salen encima de ella (los del chat quedarían debajo, tapados).
    // La hoja ocupa la pantalla entera y es transparente arriba: tocar ahí la cierra, como la barrera de siempre.
    return ScaffoldMessenger(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        resizeToAvoidBottomInset: false,
        body: Stack(
          children: [
            Positioned.fill(
              child: Semantics(
                button: true,
                label: 'Cerrar',
                child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: _cerrar),
              ),
            ),
            DraggableScrollableSheet(
              controller: _hoja,
              initialChildSize: _media,
              minChildSize: _minimo,
              maxChildSize: 1,
              snap: true,
              snapSizes: const [_media],
              builder: (context, scroll) => AnimatedContainer(
                duration: _duracion(180),
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: pal.fondoAgrupado,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(_arriba ? 0 : 16)),
                  boxShadow: const [BoxShadow(color: Color(0x26000000), blurRadius: 12, offset: Offset(0, -2))],
                ),
                child: Column(
                  children: [
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onVerticalDragUpdate: _alArrastrar,
                      onVerticalDragEnd: _alSoltar,
                      // Arriba del todo el asa pasa a ser la cabecera: crece con su transición, sin saltar.
                      child: AnimatedSize(
                        duration: _duracion(200),
                        curve: tgSalida,
                        alignment: Alignment.topCenter,
                        child: _arriba ? _cabecera() : const _Asa(),
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(bottom: teclado),
                        child: _contenido(scroll),
                      ),
                    ),
                    if (teclado <= 0) _BarraPestanas(pestanas: _pestanas, actual: _pestana, alElegir: _elegirPestana),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _cabecera() {
    final titulo = _pestana == PestanaAdjuntar.galeria ? null : _pestana.titulo;
    return Padding(
      padding: EdgeInsets.only(top: widget.altoBarraSuperior),
      child: SizedBox(
        height: 56,
        child: Row(
          children: [
            IconButton(
              tooltip: 'Cerrar',
              onPressed: () => Navigator.of(context).maybePop(),
              icon: Icon(Icons.arrow_back_rounded, color: pal.tinta),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: titulo != null
                  ? Text(titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: pal.tinta))
                  : TituloDeGaleria(control: _galeria),
            ),
          ],
        ),
      ),
    );
  }

  Widget _contenido(ScrollController scroll) {
    return switch (_pestana) {
      PestanaAdjuntar.galeria => PestanaGaleria(control: _galeria, scroll: scroll, terminar: _terminar),
      PestanaAdjuntar.archivo => PestanaArchivo(control: _archivo, scroll: scroll, terminar: _terminar),
      PestanaAdjuntar.ubicacion => PestanaUbicacion(
          control: _ubicacion,
          scroll: scroll,
          terminar: _terminar,
          enVivo: widget.ubicacionEnVivo,
          destino: widget.destino,
        ),
      PestanaAdjuntar.contacto => PestanaContacto(
          buscar: widget.buscarContactos,
          destino: widget.destino,
          scroll: scroll,
          terminar: _terminar,
          expandir: _expandir,
        ),
      PestanaAdjuntar.musica => PestanaMusica(control: _musica, scroll: scroll, terminar: _terminar, expandir: _expandir),
    };
  }
}

class _Asa extends StatelessWidget {
  const _Asa();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: altoAsa,
      child: Center(
        child: Container(width: 36, height: 4, decoration: BoxDecoration(color: pal.gris2.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(2))),
      ),
    );
  }
}

/// La barra de abajo: icono y nombre; la elegida, con su pastilla y el color del acento.
class _BarraPestanas extends StatelessWidget {
  const _BarraPestanas({required this.pestanas, required this.actual, required this.alElegir});

  final List<PestanaAdjuntar> pestanas;
  final PestanaAdjuntar actual;
  final ValueChanged<PestanaAdjuntar> alElegir;

  @override
  Widget build(BuildContext context) {
    final abajo = MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(8, 4, 8, 8 + abajo),
      child: Container(
        height: altoBarraDePestanas - 12,
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: pal.tarjeta,
          borderRadius: BorderRadius.circular(22),
          boxShadow: const [BoxShadow(color: Color(0x14000000), blurRadius: 8, offset: Offset(0, 1))],
        ),
        child: Row(
          children: [
            for (final p in pestanas) Expanded(child: _Pestana(pestana: p, elegida: p == actual, alTocar: () => alElegir(p))),
          ],
        ),
      ),
    );
  }
}

class _Pestana extends StatelessWidget {
  const _Pestana({required this.pestana, required this.elegida, required this.alTocar});

  final PestanaAdjuntar pestana;
  final bool elegida;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final quieto = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final color = elegida ? legibleSobre(pal.tgAzulTexto, pal.seleccion) : pal.gris;
    return Semantics(
      button: true,
      selected: elegida,
      label: pestana.nombre,
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('pestana_${pestana.name}'),
        borderRadius: BorderRadius.circular(18),
        onTap: alTocar,
        child: AnimatedContainer(
          duration: quieto ? Duration.zero : const Duration(milliseconds: 200),
          curve: tgSalida,
          decoration: BoxDecoration(color: elegida ? pal.seleccion : Colors.transparent, borderRadius: BorderRadius.circular(18)),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(elegida ? pestana.iconoElegido : pestana.icono, size: 24, color: elegida ? pal.tgAzul : pal.gris),
              const SizedBox(height: 2),
              Text(
                pestana.nombre,
                maxLines: 1,
                overflow: TextOverflow.fade,
                softWrap: false,
                style: TextStyle(fontFamily: 'Inter', fontSize: 11.5, fontWeight: elegida ? FontWeight.w600 : FontWeight.w500, color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Piezas que comparten las pestañas ────────────────────────────────────────────────────────────────────────────────

/// La hoja abre a esta parte del alto de la pantalla.
const alturaMediaDeLaHoja = 0.6;

/// Lo que ocupan arriba el asa y abajo la barra de pestañas (sin la barra de gestos del teléfono).
const altoAsa = 22.0;
const altoBarraDePestanas = 74.0;

/// Lo que le queda a una pestaña con la hoja a media altura: así la de Ubicación cabe entera sin subirla.
double altoUtilAMediaHoja(BuildContext context) =>
    MediaQuery.sizeOf(context).height * alturaMediaDeLaHoja - altoAsa - altoBarraDePestanas - MediaQuery.paddingOf(context).bottom;

Duration duracionAdjuntar(BuildContext context, [int ms = 200]) =>
    (MediaQuery.maybeDisableAnimationsOf(context) ?? false) ? Duration.zero : Duration(milliseconds: ms);

/// Un color de texto (el acento, el verde de «tiempo real») sobre [fondo] con el contraste de la auditoría (4,5:1): con
/// su mismo tono, más oscuro sobre lo claro y más claro sobre lo oscuro, lo justo. Uno que ya se lee no se toca.
Color legibleSobre(Color texto, Color fondo) {
  var h = HSLColor.fromColor(texto);
  final sobreClaro = fondo.computeLuminance() > 0.35;
  for (var i = 0; i < 40 && Paleta.contraste(h.toColor(), fondo) < Paleta.contrasteMinimo; i++) {
    h = h.withLightness((h.lightness + (sobreClaro ? -0.02 : 0.02)).clamp(0.03, 0.97));
  }
  return h.toColor();
}

/// El botón redondo de enviar con cuántos van (aparece al elegir algo, como Telegram).
class BotonEnviarAdjuntos extends StatelessWidget {
  const BotonEnviarAdjuntos({super.key, required this.cuantos, required this.alTocar, this.ocupado = false});

  final int cuantos;
  final VoidCallback alTocar;
  final bool ocupado;

  @override
  Widget build(BuildContext context) {
    final d = duracionAdjuntar(context);
    return IgnorePointer(
      ignoring: cuantos == 0,
      child: AnimatedScale(
        scale: cuantos > 0 ? 1 : 0.4,
        duration: d,
        curve: tgSalida,
        child: AnimatedOpacity(
          opacity: cuantos > 0 ? 1 : 0,
          duration: d,
          child: Semantics(
            button: true,
            label: cuantos == 1 ? 'Enviar 1' : 'Enviar $cuantos',
            excludeSemantics: true,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Material(
                  color: pal.tgAzul,
                  shape: const CircleBorder(),
                  elevation: 3,
                  shadowColor: const Color(0x55000000),
                  child: InkWell(
                    key: const ValueKey('adjuntar_enviar'),
                    customBorder: const CircleBorder(),
                    onTap: ocupado ? null : alTocar,
                    child: SizedBox(
                      width: 56,
                      height: 56,
                      child: Center(
                        child: ocupado
                            ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                            : const Padding(padding: EdgeInsets.only(left: 3), child: Icon(Icons.send_rounded, color: Colors.white, size: 24)),
                      ),
                    ),
                  ),
                ),
                if (cuantos > 0)
                  Positioned(
                    right: -3,
                    top: -3,
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 22),
                      height: 22,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(11), border: Border.all(color: pal.tgAzul, width: 1.5)),
                      alignment: Alignment.center,
                      child: Text('$cuantos',
                          style: TextStyle(fontFamily: 'Inter', fontSize: 12, fontWeight: FontWeight.w700, color: legibleSobre(pal.tgAzulTexto, pal.tarjeta), height: 1)),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// El círculo de elegir de una foto o una fila: vacío, o lleno del acento con el número de orden ([numero] > 0).
class CirculoElegido extends StatelessWidget {
  const CirculoElegido({super.key, required this.numero, this.sobreFoto = true, this.conNumero = true});

  final int numero;

  /// Sobre una foto lleva el borde blanco y un velo; sobre una fila, el borde gris.
  final bool sobreFoto;

  /// En una lista basta la palomita.
  final bool conNumero;

  @override
  Widget build(BuildContext context) {
    final elegido = numero > 0;
    return AnimatedContainer(
      duration: duracionAdjuntar(context, 150),
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: elegido ? pal.tgAzul : (sobreFoto ? const Color(0x40000000) : Colors.transparent),
        border: Border.all(color: elegido || sobreFoto ? Colors.white : pal.gris2, width: 1.6),
      ),
      alignment: Alignment.center,
      child: !elegido
          ? null
          : conNumero
              ? Text('$numero', style: const TextStyle(fontFamily: 'Inter', fontSize: 12.5, fontWeight: FontWeight.w700, color: Colors.white, height: 1))
              : const Icon(Icons.check_rounded, size: 16, color: Colors.white),
    );
  }
}

/// Una tarjeta de filas (las de «Archivo» y «Ubicación»), con su título opcional en el color del acento.
class TarjetaAdjuntar extends StatelessWidget {
  const TarjetaAdjuntar({super.key, this.titulo, required this.children, this.margen = const EdgeInsets.fromLTRB(8, 8, 8, 0)});

  final String? titulo;
  final List<Widget> children;
  final EdgeInsets margen;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margen,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16)),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (titulo != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                child: Text(titulo!, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: legibleSobre(pal.tgAzulTexto, pal.tarjeta))),
              ),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// Una fila de una tarjeta larga que se arma a medida que se ve (Contacto, Música, «GHM Chat»: 14 nov 2026, antes iban
/// todas de una vez en una sola [TarjetaAdjuntar]). Lleva el fondo de la tarjeta por fila, con las esquinas redondas
/// arriba en la primera y abajo en la última, y se ve igual que una tarjeta entera.
class CeldaDeTarjeta extends StatelessWidget {
  const CeldaDeTarjeta({super.key, required this.primera, required this.ultima, required this.child});

  final bool primera;
  final bool ultima;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    const r = Radius.circular(16);
    return Material(
      color: pal.tarjeta,
      borderRadius: BorderRadius.vertical(top: primera ? r : Radius.zero, bottom: ultima ? r : Radius.zero),
      clipBehavior: primera || ultima ? Clip.antiAlias : Clip.none,
      child: child,
    );
  }
}

/// Una fila con su icono redondo de color, su título y su línea de abajo, como las de Telegram.
class FilaAdjuntar extends StatelessWidget {
  const FilaAdjuntar({
    super.key,
    required this.icono,
    required this.color,
    required this.titulo,
    required this.subtitulo,
    this.alTocar,
    this.colorTitulo,
    this.cargando = false,
  });

  final IconData icono;
  final Color color;
  final String titulo;
  final String subtitulo;
  final VoidCallback? alTocar;

  /// El título del color del acento (las de «Ubicación», que son acciones).
  final Color? colorTitulo;
  final bool cargando;

  @override
  Widget build(BuildContext context) {
    final apagada = alTocar == null && !cargando;
    return Opacity(
      opacity: apagada ? 0.55 : 1,
      child: InkWell(
        onTap: alTocar,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                  alignment: Alignment.center,
                  child: cargando
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white))
                      : Icon(icono, color: Colors.white, size: 23),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(titulo,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w600,
                            color: colorTitulo == null ? pal.tinta : legibleSobre(colorTitulo!, pal.tarjeta),
                          )),
                      const SizedBox(height: 2),
                      Text(subtitulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, color: pal.gris)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Lo que dice una pestaña cuando no puede enseñar lo suyo (sin permiso, vacía): nunca queda en blanco sin explicar.
class AvisoAdjuntar extends StatelessWidget {
  const AvisoAdjuntar({super.key, required this.icono, required this.titulo, required this.texto, this.acciones = const []});

  final IconData icono;
  final String titulo;
  final String texto;
  final List<Widget> acciones;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(8, 8, 8, 8),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(icono, color: pal.tgAzul, size: 24),
              const SizedBox(width: 10),
              Expanded(child: Text(titulo, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: pal.tinta))),
            ],
          ),
          const SizedBox(height: 6),
          Text(texto, style: TextStyle(fontSize: 13.5, color: pal.gris, height: 1.35)),
          if (acciones.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 4, children: acciones),
          ],
        ],
      ),
    );
  }
}

/// Una fila gris mientras carga (la música, los contactos, lo reciente), como los esqueletos de Telegram.
class FilaEsqueleto extends StatelessWidget {
  const FilaEsqueleto({super.key});

  @override
  Widget build(BuildContext context) {
    final c = pal.borde;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Container(width: 44, height: 44, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FractionallySizedBox(widthFactor: 0.62, child: Container(height: 11, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(6)))),
                const SizedBox(height: 8),
                FractionallySizedBox(widthFactor: 0.36, child: Container(height: 9, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(5)))),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// El buscador redondo de arriba de Contacto y Música. Nace con [inicial] escrito: al volver a Música enseña lo que la
/// lista sigue filtrando (14 nov 2026; antes nacía vacío con la lista filtrada).
class BuscadorAdjuntar extends StatefulWidget {
  const BuscadorAdjuntar({super.key, required this.pista, required this.alCambiar, this.alTocar, this.inicial = ''});

  final String pista;
  final ValueChanged<String> alCambiar;
  final VoidCallback? alTocar;
  final String inicial;

  @override
  State<BuscadorAdjuntar> createState() => _BuscadorAdjuntarState();
}

class _BuscadorAdjuntarState extends State<BuscadorAdjuntar> {
  late final _texto = TextEditingController(text: widget.inicial);

  @override
  void dispose() {
    _texto.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pista = widget.pista;
    return Container(
      height: 46,
      margin: const EdgeInsets.fromLTRB(8, 4, 8, 4),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(23)),
      child: Row(
        children: [
          Icon(Icons.search_rounded, color: pal.gris, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: _texto,
              onChanged: widget.alCambiar,
              onTap: widget.alTocar,
              textInputAction: TextInputAction.search,
              cursorColor: pal.tgAzul,
              style: TextStyle(fontSize: 16, color: pal.tinta),
              decoration: InputDecoration(hintText: pista, hintStyle: TextStyle(color: pal.gris), border: InputBorder.none, isDense: true),
            ),
          ),
        ],
      ),
    );
  }
}

/// El color de un documento por su tipo, como Telegram (pdf rojo, mp4 verde…).
Color colorDeArchivo(String ext, String mime) {
  final e = ext.toLowerCase();
  if (e == 'pdf') return const Color(0xFFE53935);
  if (const ['doc', 'docx', 'txt', 'rtf', 'odt'].contains(e)) return const Color(0xFF1E88E5);
  if (const ['xls', 'xlsx', 'csv', 'ods'].contains(e)) return const Color(0xFF43A047);
  if (const ['ppt', 'pptx', 'odp'].contains(e)) return const Color(0xFFFB8C00);
  if (const ['zip', 'rar', '7z'].contains(e)) return const Color(0xFF8E24AA);
  if (mime.startsWith('video/')) return const Color(0xFF43A047);
  if (mime.startsWith('audio/')) return const Color(0xFFFB8C00);
  if (mime.startsWith('image/')) return const Color(0xFF039BE5);
  if (e == 'apk') return const Color(0xFF7CB342);
  return const Color(0xFF607D8B);
}

/// El cuadrito de un documento con su extensión («pdf», «mp4»), del color de su tipo.
class IconoDeArchivo extends StatelessWidget {
  const IconoDeArchivo({super.key, required this.nombre, required this.mime, this.tamano = 46});

  final String nombre;
  final String mime;
  final double tamano;

  @override
  Widget build(BuildContext context) {
    final i = nombre.lastIndexOf('.');
    final ext = i >= 0 && i < nombre.length - 1 ? nombre.substring(i + 1).toLowerCase() : '';
    return Container(
      width: tamano,
      height: tamano,
      decoration: BoxDecoration(color: colorDeArchivo(ext, mime), borderRadius: BorderRadius.circular(8)),
      alignment: Alignment.bottomLeft,
      padding: const EdgeInsets.fromLTRB(6, 0, 4, 6),
      child: Text(
        ext.isEmpty ? '?' : (ext.length > 4 ? ext.substring(0, 4) : ext),
        maxLines: 1,
        style: const TextStyle(fontFamily: 'Inter', fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white, height: 1),
      ),
    );
  }
}

/// «Preparando 37 de 200» (18 nov 2026): junto al botón de enviar mientras se achican muchas fotos de la galería (con
/// 200, el botón girando un minuto sin decir nada parecía colgado), y en el chat mientras se copia lo que otra app
/// compartió, con su ✕ ([alCancelar]).
class AvisoPreparando extends StatelessWidget {
  const AvisoPreparando({super.key, required this.hechas, required this.total, this.alCancelar});

  final int hechas;
  final int total;
  final VoidCallback? alCancelar;

  @override
  Widget build(BuildContext context) {
    final texto = 'Preparando ${cantidadLegible(hechas)} de ${cantidadLegible(total)}';
    final cancelar = alCancelar;
    return Container(
      key: const ValueKey('adjuntar_preparando'),
      height: 40,
      padding: EdgeInsets.only(left: 14, right: cancelar == null ? 14 : 2),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [
          BoxShadow(color: Color(0x1A000000), blurRadius: 14, offset: Offset(0, 4)),
          BoxShadow(color: Color(0x0F000000), blurRadius: 2, offset: Offset(0, 1)),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              value: total <= 0 ? null : (hechas / total).clamp(0.0, 1.0),
              strokeWidth: 2.2,
              color: pal.tgAzul,
              backgroundColor: pal.borde,
            ),
          ),
          const SizedBox(width: 9),
          Semantics(
            liveRegion: true,
            child: Text(texto,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: pal.tinta,
                  fontFeatures: const [FontFeature.tabularFigures()],
                )),
          ),
          if (cancelar != null)
            IconButton(
              key: const ValueKey('preparando_cancelar'),
              tooltip: 'Cancelar',
              onPressed: cancelar,
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.close_rounded, size: 20, color: pal.gris),
            ),
        ],
      ),
    );
  }
}

/// Un aviso corto dentro de la hoja (sale por encima de ella, en su `ScaffoldMessenger`).
void avisoAdjuntar(BuildContext context, String texto) {
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(texto), duration: const Duration(seconds: 3)));
}
