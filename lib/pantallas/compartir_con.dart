import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api/compartir_entrante.dart';
import '../api/medios_telefono.dart';
import '../estado/chats_estado.dart';
import '../modelos/conversacion.dart';
import '../ui/adjuntar.dart';
import '../ui/apariencia.dart';
import '../ui/avatar.dart';

/// «Compartir con…» (18 nov 2026: «que si estoy en la galería pueda seleccionar GHM Chat para compartir y elegir el chat;
/// que me salgan los últimos 10 chats y grupos para enviarlo como envío rápido»). Arriba, lo que se manda y cuánto falta
/// por preparar; el buscador; «Envío rápido», los diez chats con lo último más reciente (los mismos que salen en el
/// «Compartir» de Android) y, debajo, todos. Tocar uno lo elige: la pantalla devuelve ese chat y él sigue (la vista previa
/// de las fotos con su pie, o la confirmación de los archivos). Atrás no manda nada.
class CompartirConPantalla extends StatefulWidget {
  const CompartirConPantalla({super.key, required this.chats, required this.lote});

  final ChatsEstado chats;

  /// El envío de [CompartirEntrante] que se está eligiendo.
  final int lote;

  @override
  State<CompartirConPantalla> createState() => _CompartirConPantallaState();
}

class _CompartirConPantallaState extends State<CompartirConPantalla> {
  String _q = '';

  void _elegir(Conversacion c) {
    HapticFeedback.selectionClick();
    Navigator.of(context).pop(c);
  }

  @override
  Widget build(BuildContext context) {
    return TemaDelChat(
      child: Scaffold(
        backgroundColor: pal.fondoAgrupado,
        appBar: AppBar(
          title: const Text('Compartir con…'),
          leading: IconButton(tooltip: 'Cancelar', icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.of(context).pop()),
        ),
        body: ListenableBuilder(
          listenable: widget.chats,
          builder: (context, _) {
            final todos = [for (final c in widget.chats.conversaciones) if (!c.archivado) c];
            final q = buscable(_q);
            final lista = q.isEmpty ? todos : [for (final c in todos) if (buscable(c.titulo).contains(q) || buscable(c.subtitulo).contains(q)) c];
            final rapidos = q.isEmpty ? recientesParaCompartir(todos) : const <Conversacion>[];
            final cargando = widget.chats.cargando && todos.isEmpty;
            return CustomScrollView(
              slivers: [
                SliverToBoxAdapter(child: LoQueSeComparte(lote: widget.lote)),
                SliverToBoxAdapter(child: BuscadorAdjuntar(pista: 'Buscar chat', alCambiar: (v) => setState(() => _q = v))),
                if (rapidos.isNotEmpty) SliverToBoxAdapter(child: _EnvioRapido(chats: rapidos, alElegir: _elegir)),
                if (cargando)
                  SliverToBoxAdapter(child: TarjetaAdjuntar(titulo: 'Todos los chats', children: [for (var i = 0; i < 5; i++) const FilaEsqueleto()]))
                else if (lista.isEmpty)
                  SliverToBoxAdapter(
                    child: TarjetaAdjuntar(
                      children: [
                        Padding(
                          padding: const EdgeInsets.all(18),
                          child: Text(
                            q.isEmpty ? 'Todavía no tienes chats.' : 'Ningún chat con «${_q.trim()}».',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: pal.gris, fontSize: 14.5),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  // Una fila por chat, armada solo cuando se ve (con 300 chats no se arman todos de una vez).
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                    sliver: SliverList.builder(
                      itemCount: lista.length + 1,
                      itemBuilder: (context, i) {
                        if (i == 0) {
                          return CeldaDeTarjeta(
                            primera: true,
                            ultima: false,
                            child: _TituloDeTarjeta(q.isEmpty ? 'Todos los chats' : 'Resultados'),
                          );
                        }
                        final c = lista[i - 1];
                        return CeldaDeTarjeta(
                          key: ValueKey('compartir_chat_${c.id}'),
                          primera: false,
                          ultima: i == lista.length,
                          child: _FilaChat(conversacion: c, conRaya: i < lista.length, alTocar: () => _elegir(c)),
                        );
                      },
                    ),
                  ),
                SliverToBoxAdapter(child: SizedBox(height: 16 + MediaQuery.paddingOf(context).bottom)),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Antes de mandar los archivos que otra app compartió (un PDF, una canción): «Enviar a Ana Pérez», con cada uno y su
/// peso. Las fotos y los videos no pasan por aquí: los confirma su vista previa. True si se tocó «Enviar».
Future<bool> confirmarArchivosCompartidos(BuildContext context, {required List<ArchivoCompartido> archivos, required String destino}) async {
  const visibles = 5;
  final ok = await showModalBottomSheet<bool>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    isScrollControlled: true,
    backgroundColor: pal.tarjeta,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (hoja) {
      final resto = archivos.length - visibles;
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Enviar a $destino', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: pal.tinta)),
            const SizedBox(height: 2),
            Text(
              archivos.length == 1 ? 'Un archivo' : '${archivos.length} archivos',
              style: TextStyle(fontSize: 13.5, color: pal.gris),
            ),
            const SizedBox(height: 12),
            for (final a in archivos.take(visibles))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    IconoDeArchivo(nombre: a.nombre, mime: a.mime, tamano: 42),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(a.nombre, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: pal.tinta)),
                          if (a.bytes > 0) Text(tamanioLegible(a.bytes), style: TextStyle(fontSize: 13, color: pal.gris)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            if (resto > 0)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(resto == 1 ? 'y 1 más' : 'y $resto más', style: TextStyle(fontSize: 13.5, color: pal.gris)),
              ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 48,
                    child: TextButton(onPressed: () => Navigator.of(hoja).pop(false), child: const Text('Cancelar')),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SizedBox(
                    height: 48,
                    child: FilledButton.icon(
                      key: const ValueKey('compartir_enviar_archivos'),
                      onPressed: () => Navigator.of(hoja).pop(true),
                      icon: const Icon(Icons.send_rounded, size: 18),
                      label: const Text('Enviar'),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
  return ok == true;
}

/// Para buscar sin mayúsculas ni acentos («jose» encuentra a «José»).
String buscable(String s) {
  const de = 'áàäâéèëêíìïîóòöôúùüûñç';
  const a = 'aaaaeeeeiiiioooouuuunc';
  final b = StringBuffer();
  for (final r in s.toLowerCase().trim().runes) {
    final ch = String.fromCharCode(r);
    final i = de.indexOf(ch);
    b.write(i >= 0 ? a[i] : ch);
  }
  return b.toString();
}

/// El avatar de un chat, como en la lista: el color de la persona en un privado, el del chat en un grupo.
Widget avatarDeChat(Conversacion c, {double radio = 23}) => Avatar(
      id: c.esGrupo || c.otroUsuarioId == 0 ? c.id : c.otroUsuarioId,
      titulo: c.titulo,
      radio: radio,
      icono: c.esPropia ? Icons.bookmark_rounded : null,
      foto: c.esPropia ? null : c.foto,
      usuarioId: c.esGrupo || c.esPropia ? null : c.otroUsuarioId,
    );

/// Lo que se manda, arriba de «Compartir con…»: la primera foto (o el icono del archivo), «3 fotos y 1 video» y, mientras
/// se prepara, «Preparando 37 de 200» con su barra.
class LoQueSeComparte extends StatelessWidget {
  const LoQueSeComparte({super.key, required this.lote});

  final int lote;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Compartido?>(
      valueListenable: CompartirEntrante.instancia.actual,
      builder: (context, v, _) {
        final c = v != null && v.lote == lote ? v : null;
        if (c == null) return const SizedBox(height: 4);
        final String linea;
        if (!c.listo) {
          linea = 'Preparando ${cantidadLegible(c.hechos)} de ${cantidadLegible(c.total)}';
        } else if (c.archivos.length == 1) {
          linea = c.archivos.first.nombre;
        } else if (c.archivos.isEmpty && c.textoCompleto.isNotEmpty) {
          linea = c.textoCompleto;
        } else {
          linea = 'Elige el chat al que va.';
        }
        return Semantics(
          container: true,
          liveRegion: !c.listo,
          child: Container(
            key: const ValueKey('compartir_resumen'),
            margin: const EdgeInsets.fromLTRB(8, 8, 8, 4),
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(16)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 14, 12),
                  child: Row(
                    children: [
                      _Miniatura(compartido: c),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(c.resumen, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: pal.tinta)),
                            const SizedBox(height: 2),
                            Text(
                              linea,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13.5, color: pal.gris, height: 1.3, fontFeatures: const [FontFeature.tabularFigures()]),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (!c.listo)
                  LinearProgressIndicator(
                    value: c.total <= 0 ? null : (c.hechos / c.total).clamp(0.0, 1.0),
                    minHeight: 3,
                    color: pal.tgAzul,
                    backgroundColor: pal.borde,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Miniatura extends StatelessWidget {
  const _Miniatura({required this.compartido});

  final Compartido compartido;

  @override
  Widget build(BuildContext context) {
    final c = compartido;
    final foto = c.archivos.where((a) => a.esFoto).firstOrNull;
    if (c.listo && foto != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image.file(
          File(foto.ruta),
          width: 52,
          height: 52,
          fit: BoxFit.cover,
          cacheWidth: (52 * MediaQuery.devicePixelRatioOf(context)).round(),
          errorBuilder: (context, e, s) => _caja(Icons.image_outlined),
        ),
      );
    }
    if (c.listo && c.archivos.length == 1 && !c.archivos.first.esFotoOVideo) {
      final a = c.archivos.first;
      return IconoDeArchivo(nombre: a.nombre, mime: a.mime, tamano: 52);
    }
    if (c.listo && c.archivos.isEmpty) return _caja(Icons.notes_rounded);
    if (c.listo && c.archivos.every((a) => a.esVideo)) return _caja(Icons.videocam_outlined);
    return _caja(c.listo ? Icons.folder_copy_outlined : Icons.photo_library_outlined);
  }

  Widget _caja(IconData i) => Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(10)),
        child: Icon(i, color: pal.gris2, size: 26),
      );
}

/// La primera fila de una tarjeta larga: su título en el color del acento, como [TarjetaAdjuntar].
class _TituloDeTarjeta extends StatelessWidget {
  const _TituloDeTarjeta(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
      child: Semantics(
        header: true,
        child: Text(texto, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: legibleSobre(pal.tgAzulTexto, pal.tarjeta))),
      ),
    );
  }
}

/// «Envío rápido»: los diez chats con lo último más reciente, en una fila que se desliza; tocar uno lo elige.
class _EnvioRapido extends StatelessWidget {
  const _EnvioRapido({required this.chats, required this.alElegir});

  final List<Conversacion> chats;
  final ValueChanged<Conversacion> alElegir;

  @override
  Widget build(BuildContext context) {
    // El avatar, su aire y dos líneas de nombre, con la letra del tamaño que tenga el teléfono.
    final alto = 6 + 4 + 54 + 6 + MediaQuery.textScalerOf(context).scale(12.5) * 1.2 * 2 + 6 + 8;
    return TarjetaAdjuntar(
      titulo: 'Envío rápido',
      children: [
        SizedBox(
          height: alto,
          child: ListView.builder(
            key: const ValueKey('compartir_rapido'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(6, 6, 6, 8),
            itemCount: chats.length,
            itemBuilder: (context, i) {
              final c = chats[i];
              final nombre = c.esPropia ? 'Mis notas' : c.titulo;
              return Semantics(
                button: true,
                label: 'Enviar a $nombre',
                excludeSemantics: true,
                child: InkWell(
                  key: ValueKey('compartir_rapido_${c.id}'),
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => alElegir(c),
                  child: SizedBox(
                    width: 76,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(height: 4),
                        avatarDeChat(c, radio: 27),
                        const SizedBox(height: 6),
                        Text(
                          nombre,
                          maxLines: 2,
                          textAlign: TextAlign.center,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5, height: 1.2, fontWeight: FontWeight.w500, color: pal.tinta),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _FilaChat extends StatelessWidget {
  const _FilaChat({required this.conversacion, required this.conRaya, required this.alTocar});

  final Conversacion conversacion;
  final bool conRaya;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final c = conversacion;
    final sub = c.esPropia
        ? 'Tus notas'
        : c.subtitulo.isNotEmpty
            ? c.subtitulo
            : (c.esGrupo ? 'Grupo' : 'Chat privado');
    return Semantics(
      button: true,
      label: 'Enviar a ${c.titulo}',
      excludeSemantics: true,
      child: InkWell(
        onTap: alTocar,
        child: Padding(
          padding: const EdgeInsets.only(left: 14),
          child: Row(
            children: [
              avatarDeChat(c),
              const SizedBox(width: 14),
              Expanded(
                child: Container(
                  constraints: const BoxConstraints(minHeight: 64),
                  padding: const EdgeInsets.only(right: 14),
                  decoration: BoxDecoration(border: conRaya ? Border(bottom: BorderSide(color: pal.rayaSuave, width: 0.6)) : null),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(c.titulo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: pal.tinta)),
                      const SizedBox(height: 2),
                      Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, color: pal.gris)),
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
