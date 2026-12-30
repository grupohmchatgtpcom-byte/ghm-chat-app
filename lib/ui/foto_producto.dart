import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../api/catalogo_offline.dart';
import '../modelos/fichas.dart';
import '../pantallas/visor_imagenes.dart';
import 'apariencia.dart';
import 'ficha_comun.dart';

/// La foto de un producto del catálogo junto a su nombre, para reconocerlo de un vistazo (conteo, 30 oct 2026). [ruta]
/// es la que da el servidor (`/uploads/img/…`, relativa); vacía, el hueco con la caja. Con foto, tocarla la abre grande.
///
/// Va sobre blanco y entera (`contain`): las fotos de producto se toman sobre fondo blanco, y recortarlas para llenar
/// el cuadro esconde justo lo que lo distingue (la tapa, la etiqueta).
class FotoProducto extends StatelessWidget {
  const FotoProducto(this.ruta, {super.key, this.lado = 52, this.nombre = '', this.cabeceras});

  final String ruta;
  final double lado;

  /// El producto, para quien usa el lector de pantalla y para el título del visor.
  final String nombre;
  final Map<String, String>? cabeceras;

  @override
  Widget build(BuildContext context) {
    final radio = BorderRadius.circular(lado >= 60 ? 12 : 10);
    final hueco = Container(
      width: lado,
      height: lado,
      alignment: Alignment.center,
      color: pal.claro(const Color(0xFFF1F5F9)),
      child: Icon(Icons.inventory_2_outlined, size: lado * 0.44, color: pal.gris2),
    );
    final rLimpia = ruta.trim();
    final rutaEfectiva = rLimpia.isEmpty
        ? ''
        : (rLimpia.startsWith('http://') || rLimpia.startsWith('https://') || rLimpia.contains('/')
            ? rLimpia
            : '/uploads/img/${Uri.encodeComponent(rLimpia)}');
    final url = rutaEfectiva.isEmpty ? '' : urlDelSitio(rutaEfectiva);
    final cuadro = Container(
      width: lado,
      height: lado,
      decoration: BoxDecoration(borderRadius: radio, border: Border.all(color: pal.borde)),
      child: ClipRRect(
        borderRadius: radio,
        child: url.isEmpty
            ? hueco
            : ColoredBox(
                color: Colors.white,
                child: FotoDeRed(url, alto: lado, ancho: lado, fit: BoxFit.contain, cabeceras: cabeceras, respaldo: hueco),
              ),
      ),
    );
    if (url.isEmpty) return ExcludeSemantics(child: cuadro);
    return Semantics(
      button: true,
      label: nombre.isEmpty ? 'Ver la foto del producto' : 'Ver la foto de $nombre',
      child: GestureDetector(
        onTap: () => verImagenes(context, [NetworkImage(url, headers: cabeceras)], titulo: nombre),
        child: cuadro,
      ),
    );
  }
}

/// Foto de producto de catálogo con caché local automática en disco:
/// si la miniatura está guardada en [CatalogoOffline], se lee directamente del teléfono
/// sin depender de conexión; si no, muestra de red y la guarda en segundo plano.
class FotoProductoCatalogo extends StatelessWidget {
  const FotoProductoCatalogo({
    super.key,
    required this.api,
    required this.url,
    this.fit = BoxFit.contain,
    this.vacio,
    this.ancho,
    this.alto,
  });

  final Api api;
  final String url;
  final BoxFit fit;
  final Widget? vacio;
  final double? ancho;
  final double? alto;

  @override
  Widget build(BuildContext context) {
    final fallback = vacio ?? Icon(Icons.image_outlined, size: (ancho ?? 48) * 0.5, color: pal.gris2);
    final limpio = url.trim();
    if (!CatalogoOffline.esUrlFotoValida(limpio)) return fallback;

    final archivo = CatalogoOffline.instancia.archivoFotoEnDisco(limpio);
    if (archivo != null) {
      return Image.file(
        archivo,
        fit: fit,
        width: ancho,
        height: alto,
        errorBuilder: (_, __, ___) => fallback,
      );
    }

    unawaited(CatalogoOffline.instancia.cachearFotoEnFondo(api, limpio));
    final completa = limpio.startsWith('http') ? limpio : urlDelSitio(limpio);
    return Image.network(
      completa,
      fit: fit,
      width: ancho,
      height: alto,
      errorBuilder: (_, __, ___) => fallback,
    );
  }
}
