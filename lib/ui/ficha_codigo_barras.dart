import 'package:flutter/material.dart';

import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../pantallas/codigos_barras.dart';
import '../pantallas/visor_imagenes.dart';
import 'apariencia.dart';
import 'ficha_checkin_equipo.dart' show DatosDeFicha, RecuadroFicha;
import 'ficha_comun.dart';
import 'ficha_tarjetas.dart' show ContextoFicha;

// La ficha de «Códigos de barras» en el chat (app 0.9.33, 10 nov 2026, contrato de «sistema normal», `AvisoCodigo` en el
// servidor): sale por las Reglas cuando alguien le pone su código a un producto, se lo cambia o le toma sus fotos. Se pinta
// del snapshot: el producto, el código de ESA carga (y el de antes si cambió), sus fotos y quién. «Ver el producto» abre su
// ficha de la herramienta; tiene su hilo de comentarios (`avisos/hilos/codigo_barras/{producto}`).

class TarjetaCodigoBarras extends StatelessWidget {
  const TarjetaCodigoBarras({super.key, required this.ficha, required this.c, required this.comentar});

  final FichaAccion ficha;
  final ContextoFicha c;
  final Widget comentar;

  @override
  Widget build(BuildContext context) {
    final s = ficha.snapshot;
    final evento = txt(s, 'evento');
    final titulo = txt(s, 'evento_label').isNotEmpty
        ? txt(s, 'evento_label')
        : switch (evento) { 'cambiado' => 'Código cambiado', 'fotos' => 'Fotos del producto', _ => 'Código nuevo' };
    final id = ficha.entidadId > 0 ? ficha.entidadId : aInt(s['producto_id']);
    final producto = txt(s, 'producto').isEmpty ? 'Producto' : txt(s, 'producto');
    final datos = [txt(s, 'sku').isEmpty ? '' : 'SKU ${txt(s, 'sku')}', txt(s, 'marca'), txt(s, 'categoria')].where((x) => x.isNotEmpty).join(' · ');
    final codigo = txt(s, 'codigo');
    final antes = txt(s, 'antes');
    final fotos = [for (final f in aListaDeMapas(s['fotos'])) if (txt(f, 'foto').isNotEmpty) f];
    final cuando = '${txt(s, 'fecha')}${txt(s, 'hora').isEmpty ? '' : ', ${txt(s, 'hora')}'}';
    return CajaFicha(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CabeceraFicha(
            icono: '🔖',
            titulo: titulo,
            color: const Color(0xFF0F766E),
            sello: codigo.isEmpty ? null : Sello(aBool(s['interno']) ? 'Generado' : (txt(s, 'tipo').isEmpty ? 'De fábrica' : txt(s, 'tipo')), tonoGris),
          ),
          Text(producto, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, height: 1.2, letterSpacing: -0.2, color: pal.tinta)),
          if (datos.isNotEmpty)
            Padding(padding: const EdgeInsets.only(top: 2), child: Text(datos, style: TextStyle(fontSize: 12.5, color: pal.gris))),
          if (codigo.isNotEmpty)
            Container(
              key: const ValueKey('ficha_codigo_barras'),
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              decoration: BoxDecoration(color: pal.claro(const Color(0xFFF8FAFC)), borderRadius: BorderRadius.circular(10), border: Border.all(color: pal.borde)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(codigo, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: 1, fontFamily: 'monospace', color: pal.tinta)),
                  if (antes.isNotEmpty)
                    Text('Antes: $antes', style: TextStyle(fontSize: 12.5, color: pal.gris, decoration: TextDecoration.lineThrough)),
                ],
              ),
            ),
          if (fotos.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  for (var i = 0; i < fotos.length && i < 3; i++) ...[
                    if (i > 0) const SizedBox(width: 6),
                    Expanded(child: _Foto(fotos: fotos, i: i, producto: producto)),
                  ],
                ],
              ),
            ),
          if (evento == 'fotos' && aInt(s['fotos_nuevas']) > 0)
            RecuadroFicha(tono: tonoVerde, titulo: '${aInt(s['fotos_nuevas'])} ${aInt(s['fotos_nuevas']) == 1 ? 'foto nueva' : 'fotos nuevas'}', texto: ''),
          DatosDeFicha([
            if (txt(s, 'origen_txt').isNotEmpty) ('Cómo', txt(s, 'origen_txt')),
            if (txt(s, 'quien').isNotEmpty) ('Por', txt(s, 'quien')),
            if (txt(s, 'fecha').isNotEmpty) ('Fecha', cuando),
          ]),
          BotonFicha(
            key: const ValueKey('ficha_ver_producto_codigo'),
            texto: 'Ver el producto',
            claro: true,
            alTocar: id <= 0
                ? null
                : () => Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => FichaCodigoPantalla(api: c.api, id: id, nombre: producto))),
          ),
          comentar,
        ],
      ),
    );
  }
}

class _Foto extends StatelessWidget {
  const _Foto({required this.fotos, required this.i, required this.producto});

  final List<Map<String, dynamic>> fotos;
  final int i;
  final String producto;

  @override
  Widget build(BuildContext context) {
    final f = fotos[i];
    return Semantics(
      button: true,
      label: 'Ver la foto «${txt(f, 'p')}» de $producto',
      child: GestureDetector(
        onTap: () => verImagenes(
          context,
          [for (final x in fotos) NetworkImage(urlDelSitio(txt(x, 'foto')))],
          inicial: i,
          titulo: producto,
          titulos: [for (final x in fotos) txt(x, 'p')],
        ),
        child: Stack(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: AspectRatio(aspectRatio: 1, child: FotoDeRed(urlDelSitio(txt(f, 'foto')))),
            ),
            if (aBool(f['nueva']))
              Positioned(
                left: 4,
                top: 4,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(color: const Color(0xCC16A34A), borderRadius: BorderRadius.circular(99)),
                  child: const Text('Nueva', style: TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w800)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
