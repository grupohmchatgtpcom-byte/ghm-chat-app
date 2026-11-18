import 'package:flutter/material.dart';

import '../modelos/fichas.dart' show urlDelSitio;
import '../modelos/util.dart';
import '../pantallas/visor_imagenes.dart';
import 'apariencia.dart';
import 'ficha_comun.dart';

// Las 4 vistas de un carro —frente, lado del chofer, atrás y lado del copiloto— que piden «Lavado de carro» (antes y
// después) y «Marcar salida» (18 nov 2026, `App\Vehiculos\Diario\CuatroFotos` del servidor). Una sola pieza para la
// herramienta, la ficha del chat y el panel del control diario: el mismo orden, los mismos nombres y la misma forma de
// verlas. Como la web: la salida en una cuadrícula de 2×2 con el nombre de la vista encima de cada foto
// (`renderizarTarjetaSalida`), y el lavado en una tabla «Antes | Después» con una fila por vista (`renderizarTarjetaLavado`).

/// Las vistas en el orden en que se rodea el carro (`CuatroFotos::ANGULOS`). Las claves son los campos del envío:
/// `antes[frente]`, `despues[chofer]`, `fotos[atras]`…
const angulosDelCarro = <({String clave, String nombre})>[
  (clave: 'frente', nombre: 'Frente'),
  (clave: 'chofer', nombre: 'Lado del chofer'),
  (clave: 'atras', nombre: 'Atrás'),
  (clave: 'copiloto', nombre: 'Lado del copiloto'),
];

/// Las vistas que manda el servidor en `angulos` (un mapa clave → nombre, o una lista `{clave, nombre}`). El orden y las
/// claves son siempre las de [angulosDelCarro] (son las que el servidor exige); del servidor se toma solo el nombre.
List<({String clave, String nombre})> angulosDe(Object? j) {
  final nombres = <String, String>{};
  if (j is Map) {
    j.forEach((k, v) => nombres['$k'] = aTexto(v).trim());
  } else if (j is List) {
    for (final m in aListaDeMapas(j)) {
      nombres[aTexto(m['clave'])] = aTexto(m['nombre']).trim();
    }
  }
  return [
    for (final a in angulosDelCarro) (clave: a.clave, nombre: (nombres[a.clave] ?? '').isEmpty ? a.nombre : nombres[a.clave]!),
  ];
}

/// El nombre de una vista: el que trae, o el de su clave si lo que trae es la clave (`atras` → «Atrás»).
String nombreDeVista(String a) {
  final t = a.trim();
  for (final x in angulosDelCarro) {
    if (x.clave == t) return x.nombre;
  }
  return t;
}

/// Una vista guardada: su nombre (`a`) y su foto (la salida), o su antes y su después (el lavado). Las rutas pueden ser
/// relativas a public/ (las fichas del chat) o la URL entera (el panel): `urlDelSitio` sirve a las dos.
class VistaDelCarro {
  const VistaDelCarro({required this.nombre, this.foto = '', this.antes = '', this.despues = ''});

  factory VistaDelCarro.fromJson(Map<String, dynamic> j) => VistaDelCarro(
        nombre: nombreDeVista(aTexto(j['a'])),
        foto: aTexto(j['foto']).trim(),
        antes: aTexto(j['antes']).trim(),
        despues: aTexto(j['despues']).trim(),
      );

  final String nombre;
  final String foto;
  final String antes;
  final String despues;
}

/// Las vistas de una ficha o del panel (`fotos` o `vistas`: `[{a, foto}]` o `[{a, antes, despues}]`).
List<VistaDelCarro> vistasDelCarro(Object? lista) => [for (final m in aListaDeMapas(lista)) VistaDelCarro.fromJson(m)];

/// Las fotos de una salida: una cuadrícula de 2 columnas de fotos cuadradas con el nombre de la vista encima, sobre un
/// degradado (la de impar, a lo ancho). Tocar una abre el visor con las cuatro.
class CuadriculaDeVistas extends StatelessWidget {
  const CuadriculaDeVistas({super.key, required this.vistas, this.titulo = 'Salida', this.prefijo = 'vista'});

  final List<VistaDelCarro> vistas;

  /// El título del visor.
  final String titulo;

  /// El comienzo de la clave de cada foto (`vista_foto_0`…), para las pruebas.
  final String prefijo;

  @override
  Widget build(BuildContext context) {
    final con = [for (final v in vistas) if (v.foto.isNotEmpty) v];
    if (con.isEmpty) return const SizedBox.shrink();
    void ver(int i) => verImagenes(
          context,
          [for (final v in con) NetworkImage(urlDelSitio(v.foto))],
          inicial: i,
          titulo: titulo,
          titulos: [for (final v in con) v.nombre],
        );
    return LayoutBuilder(builder: (context, c) {
      const espacio = 6.0;
      final lado = (c.maxWidth - espacio) / 2;
      return Wrap(
        spacing: espacio,
        runSpacing: espacio,
        children: [
          for (var i = 0; i < con.length; i++)
            SizedBox(
              width: con.length.isOdd && i == con.length - 1 ? c.maxWidth : lado,
              height: lado,
              child: _FotoDeVista(
                key: ValueKey('${prefijo}_foto_$i'),
                url: con[i].foto,
                nombre: con[i].nombre,
                etiqueta: '${con[i].nombre}. Ver la foto',
                alTocar: () => ver(i),
              ),
            ),
        ],
      );
    });
  }
}

/// Las fotos de un lavado: la cabecera «Antes | Después» y una fila por vista con su nombre y sus dos fotos lado a lado.
/// Tocar una abre el visor con todas, en el orden de la tabla («Frente · antes», «Frente · después»…).
class TablaAntesDespues extends StatelessWidget {
  const TablaAntesDespues({super.key, required this.vistas, this.titulo = 'Lavado', this.prefijo = 'lavado'});

  final List<VistaDelCarro> vistas;
  final String titulo;
  final String prefijo;

  @override
  Widget build(BuildContext context) {
    if (vistas.isEmpty) return const SizedBox.shrink();
    // Las fotos que hay, en el orden de la tabla: cada celda sabe cuál es la suya en el visor.
    final urls = <String>[];
    final titulos = <String>[];
    final indice = <String, int>{};
    for (var i = 0; i < vistas.length; i++) {
      final v = vistas[i];
      if (v.antes.isNotEmpty) {
        indice['$i-a'] = urls.length;
        urls.add(v.antes);
        titulos.add('${v.nombre} · antes');
      }
      if (v.despues.isNotEmpty) {
        indice['$i-d'] = urls.length;
        urls.add(v.despues);
        titulos.add('${v.nombre} · después');
      }
    }
    void ver(int i) => verImagenes(context, [for (final u in urls) NetworkImage(urlDelSitio(u))], inicial: i, titulo: titulo, titulos: titulos);
    final cabecera = TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.6, color: pal.gris);
    Widget celda(int fila, String url, bool despues) {
      final k = indice['$fila-${despues ? 'd' : 'a'}'];
      final cuando = despues ? 'después' : 'antes';
      return Expanded(
        child: AspectRatio(
          aspectRatio: 4 / 3,
          child: url.isEmpty || k == null
              ? Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: pal.claro(const Color(0xFFF1F5F9)), borderRadius: BorderRadius.circular(10), border: Border.all(color: pal.borde)),
                  child: Text('Sin foto', style: TextStyle(fontSize: 12, color: pal.gris)),
                )
              : _FotoDeVista(
                  key: ValueKey('${prefijo}_foto_$k'),
                  url: url,
                  etiqueta: '${vistas[fila].nombre}, $cuando. Ver la foto',
                  alTocar: () => ver(k),
                  aro: despues ? pal.oscuro(const Color(0xFF0E7490)) : null,
                ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(children: [
            Expanded(child: Text('ANTES', style: cabecera)),
            const SizedBox(width: 6),
            Expanded(child: Text('DESPUÉS', style: cabecera.copyWith(color: pal.oscuro(const Color(0xFF0E7490))))),
          ]),
        ),
        for (var i = 0; i < vistas.length; i++)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(vistas[i].nombre, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.tinta2)),
                ),
                Row(children: [celda(i, vistas[i].antes, false), const SizedBox(width: 6), celda(i, vistas[i].despues, true)]),
              ],
            ),
          ),
      ],
    );
  }
}

/// Una foto de una vista: redondeada, gris mientras baja; con [nombre], el nombre encima sobre un degradado.
class _FotoDeVista extends StatelessWidget {
  const _FotoDeVista({super.key, required this.url, required this.etiqueta, required this.alTocar, this.nombre = '', this.aro});

  final String url;
  final String etiqueta;
  final VoidCallback alTocar;
  final String nombre;
  final Color? aro;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: etiqueta,
      child: GestureDetector(
        onTap: alTocar,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Container(
            foregroundDecoration: aro == null ? null : BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: aro!.withValues(alpha: 0.55), width: 2)),
            color: pal.claro(const Color(0xFFE2E8F0)),
            child: Stack(
              fit: StackFit.expand,
              children: [
                FotoDeRed(urlDelSitio(url)),
                if (nombre.isNotEmpty)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(8, 20, 8, 7),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0xD10F172A), Color(0x000F172A)]),
                      ),
                      child: Text(nombre, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: Colors.white)),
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
