import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../api/api.dart';
import '../estado/cashea_estado.dart' show czNumero, czPlural, czUsd;
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/ficha_comun.dart';
import '../ui/foto_producto.dart';
import 'cashea.dart' show MontoCz;
import 'meta_tienda.dart' show metaCantidad, metaFaltaTxt, metaPct, metaRankingSub, metaUsd0;
import 'ventas.dart' show abrirHojaFactura;

// Catálogo del mes (Más vendidos, CM, CX y Recomendados), facturas por producto vendido y Ranking rediseñado en USD
// para «Meta de la tienda» (`ab8b3193` y `a2247c6c`, 17 dic 2026).

Color get _pPapel => pal.tarjeta;
Color get _pSuelo => pal.pantalla(const Color(0xFFF1F5F9));
Color get _pHueco => pal.claro(const Color(0xFFF1F5F9));
Color get _pTinta => pal.tinta;
Color get _pGris => pal.gris;
Color get _pLinea => pal.claro(const Color(0xFFE2E8F0));
Color get _pRaya => pal.nocturno ? pal.gris2 : const Color(0xFF64748B);
Color get _pVerde => pal.oscuro(const Color(0xFF15803D));
Color get _pVerdeVivo => pal.oscuro(const Color(0xFF16A34A));
Color get _pVerdeVelo => pal.claro(const Color(0xFFDCFCE7));
Color get _pRojo => pal.oscuro(const Color(0xFFB91C1C));
Color get _pAzul => pal.oscuro(const Color(0xFF1D4ED8));
Color get _pAzulVelo => pal.claro(const Color(0xFFDBEAFE));
Color get _pTuyaFondo => pal.claro(const Color(0xFFEFF6FF));
Color get _pTuyaBorde => pal.claro(const Color(0xFF93C5FD));

List<(Color, Color)> get _pMedallas => [
      (pal.claro(const Color(0xFFFDE68A)), pal.oscuro(const Color(0xFF78350F))),
      (pal.claro(const Color(0xFFE2E8F0)), pal.oscuro(const Color(0xFF334155))),
      (pal.claro(const Color(0xFFFED7AA)), pal.oscuro(const Color(0xFF7C2D12))),
    ];

const _tabular = [FontFeature.tabularFigures()];
const _mesesCortos = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];

String _sinAcentos(String s) {
  const origen = 'áàäâãéèëêíìïîóòöôõúùüûñçÁÀÄÂÃÉÈËÊÍÌÏÎÓÒÖÔÕÚÙÜÛÑÇ';
  const destino = 'aaaaaeeeeiiiiooooouuuuncaaaaaeeeeiiiiooooouuuunc';
  var r = s.toLowerCase();
  for (var i = 0; i < origen.length; i++) {
    r = r.replaceAll(origen[i], destino[i]);
  }
  return r;
}

/// Ordena productos del catálogo por `'monto'` ($) o `'unidades'`.
List<Map<String, dynamic>> ordenarProductosMeta(List<Map<String, dynamic>> lista, String criterio) {
  final copia = List<Map<String, dynamic>>.from(lista);
  copia.sort((a, b) {
    if (criterio == 'unidades') {
      final c = aNum(b['unidades']).compareTo(aNum(a['unidades']));
      return c != 0 ? c : aNum(b['monto']).compareTo(aNum(a['monto']));
    }
    final c = aNum(b['monto']).compareTo(aNum(a['monto']));
    return c != 0 ? c : aNum(b['unidades']).compareTo(aNum(a['unidades']));
  });
  return copia;
}

/// Pastilla compacta para identificar productos `CM` o `CX`.
class TagTipoMeta extends StatelessWidget {
  const TagTipoMeta(this.tipo, {super.key});

  final String tipo;

  @override
  Widget build(BuildContext context) {
    final esCm = tipo.toUpperCase() == 'CM';
    final fondo = esCm ? pal.claro(const Color(0xFFDBEAFE)) : pal.claro(const Color(0xFFF3E8FF));
    final letra = esCm ? pal.oscuro(const Color(0xFF1D4ED8)) : pal.oscuro(const Color(0xFF6D28D9));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(6)),
      child: Text(
        tipo.toUpperCase(),
        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 0.3, color: letra),
      ),
    );
  }
}

/// Fila interactiva de CM o CX dentro del panel principal del anillo (`Productos CM vendidos` / `Productos CX vendidos`).
class CifraCmcxInteractiva extends StatelessWidget {
  const CifraCmcxInteractiva({
    super.key,
    required this.tipo,
    required this.monto,
    required this.unidades,
    required this.cuando,
    required this.alTocar,
  });

  final String tipo;
  final double monto;
  final double unidades;
  final String cuando;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final hayUds = unidades > 0.0005;
    final baseSub = hayUds
        ? '${metaCantidad(unidades)} ${(unidades - 1).abs() < 0.0005 ? 'vendido' : 'vendidos'} $cuando'
        : 'ninguno $cuando';

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: alTocar,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        TagTipoMeta(tipo),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'Productos $tipo vendidos',
                            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: _pGris, height: 1.3),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: baseSub),
                          if (hayUds) ...[
                            const TextSpan(text: ' · '),
                            TextSpan(
                              text: 'Ver productos',
                              style: TextStyle(fontWeight: FontWeight.w700, color: _pAzul),
                            ),
                          ],
                        ],
                      ),
                      style: TextStyle(fontSize: 12, color: _pGris, height: 1.35, fontFeatures: _tabular),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                czUsd(monto),
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _pTinta, fontFeatures: _tabular),
              ),
              const SizedBox(width: 3),
              Icon(Icons.chevron_right_rounded, size: 19, color: _pGris),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fila de un producto en el catálogo del mes (`Más vendidos`, `CM` o `CX`).
class FilaProductoCatalogoMeta extends StatelessWidget {
  const FilaProductoCatalogoMeta({
    super.key,
    required this.x,
    required this.indice,
    required this.orden,
    required this.mostrarTipo,
    required this.puedeVerFacturas,
    this.alTocar,
  });

  final Map<String, dynamic> x;
  final int indice;
  final String orden;
  final bool mostrarTipo;
  final bool puedeVerFacturas;
  final VoidCallback? alTocar;

  @override
  Widget build(BuildContext context) {
    final pos = indice + 1;
    final medalla = pos >= 1 && pos <= 3 ? _pMedallas[pos - 1] : null;
    final tipo = txt(x, 'tipo').toUpperCase();
    final unidades = aNum(x['unidades']);
    final monto = aNum(x['monto']);
    final udsTxt = '${metaCantidad(unidades)} ${(unidades - 1).abs() < 0.0005 ? 'vendido' : 'vendidos'}';
    final interactivo = puedeVerFacturas && aInt(x['variation_id']) > 0 && alTocar != null;

    final contenido = Padding(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
      child: Row(
        children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: medalla?.$1 ?? _pHueco,
              shape: BoxShape.circle,
            ),
            child: Text(
              '$pos',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: medalla?.$2 ?? _pGris,
                fontFeatures: _tabular,
              ),
            ),
          ),
          const SizedBox(width: 10),
          FotoProducto(txt(x, 'imagen'), lado: 50, nombre: txt(x, 'nombre')),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    children: [
                      if (mostrarTipo && (tipo == 'CM' || tipo == 'CX')) ...[
                        WidgetSpan(
                          alignment: PlaceholderAlignment.middle,
                          child: Padding(
                            padding: const EdgeInsets.only(right: 5),
                            child: TagTipoMeta(tipo),
                          ),
                        ),
                      ],
                      TextSpan(text: txt(x, 'nombre')),
                    ],
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13.8, fontWeight: FontWeight.w700, color: _pTinta, height: 1.28),
                ),
                const SizedBox(height: 2),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: 'Prom. ${czUsd(x['precio'])} c/u'),
                      if (interactivo) ...[
                        const TextSpan(text: ' · '),
                        TextSpan(
                          text: 'Ver facturas',
                          style: TextStyle(fontWeight: FontWeight.w700, color: _pAzul),
                        ),
                      ],
                    ],
                  ),
                  style: TextStyle(fontSize: 12, color: _pGris, fontFeatures: _tabular),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                orden == 'unidades' ? metaCantidad(unidades) : czUsd(monto),
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.2,
                  color: _pTinta,
                  fontFeatures: _tabular,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                orden == 'unidades' ? czUsd(monto) : udsTxt,
                style: TextStyle(fontSize: 11.8, fontWeight: FontWeight.w600, color: _pGris, fontFeatures: _tabular),
              ),
            ],
          ),
          if (interactivo) ...[
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, size: 18, color: _pGris),
          ],
        ],
      ),
    );

    if (!interactivo) return contenido;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: ValueKey('mt_prod_ver_${aInt(x['variation_id'])}'),
        borderRadius: BorderRadius.circular(14),
        onTap: alTocar,
        child: contenido,
      ),
    );
  }
}

/// Panel de productos del mes en el tablero principal con pestañas `Más vendidos`, `CM`, `CX` y `Recomendados`.
class PanelCatalogoProductosMeta extends StatelessWidget {
  const PanelCatalogoProductosMeta({
    super.key,
    required this.datos,
    required this.tablero,
    required this.tabActiva,
    required this.orden,
    required this.verFacturas,
    required this.alCambiarTab,
    required this.alCambiarOrden,
    required this.alAbrirCatalogoCompleto,
    required this.alAbrirFacturasProducto,
    required this.constructorRecomendados,
  });

  final Map<String, dynamic> datos;
  final Map<String, dynamic> tablero;
  final String tabActiva;
  final String orden;
  final bool verFacturas;
  final ValueChanged<String> alCambiarTab;
  final ValueChanged<String> alCambiarOrden;
  final ValueChanged<String> alAbrirCatalogoCompleto;
  final ValueChanged<Map<String, dynamic>> alAbrirFacturasProducto;
  final List<Widget> Function(Map<String, dynamic> rec) constructorRecomendados;

  @override
  Widget build(BuildContext context) {
    final cat = aMapa(tablero['catalogo_mes']);
    final tot = aMapa(cat['totales']);
    final totTop = aMapa(tot['mas_vendidos']);
    final totCm = aMapa(tot['cm']);
    final totCx = aMapa(tot['cx']);

    final recRaw = aMapa(tablero['recomendados']);
    final recLista = aListaDeMapas(recRaw['lista']);
    final hayRec = recLista.isNotEmpty;

    final nTop = aInt(totTop['productos']) > 0 ? aInt(totTop['productos']) : aListaDeMapas(cat['mas_vendidos']).length;
    final nCm = aInt(totCm['productos']) > 0 ? aInt(totCm['productos']) : aListaDeMapas(cat['cm']).length;
    final nCx = aInt(totCx['productos']) > 0 ? aInt(totCx['productos']) : aListaDeMapas(cat['cx']).length;

    if (nTop <= 0 && !hayRec) return const SizedBox.shrink();

    final tabs = <({String id, String txt, int n})>[
      (id: 'mas_vendidos', txt: 'Más vendidos', n: nTop),
      (id: 'cm', txt: 'CM', n: nCm),
      (id: 'cx', txt: 'CX', n: nCx),
      if (hayRec) (id: 'recomendados', txt: 'Recomendados', n: recLista.length),
    ];

    final tab = tabs.any((t) => t.id == tabActiva) ? tabActiva : 'mas_vendidos';
    final todas = aBool(datos['todas']);
    final esMes = datos['es_mes'] != false;
    final etiquetaPeriodo = esMes
        ? txt(datos, 'nombre_mes')
        : (txt(datos, 'nombre_corto').isNotEmpty ? txt(datos, 'nombre_corto') : txt(datos, 'titulo'));
    final ambito = todas ? 'todas las tiendas' : 'la tienda';

    final (titulo, subtitulo) = switch (tab) {
      'cm' => ('Productos CM vendidos', 'Detalle de productos tipo CM vendidos en $etiquetaPeriodo'),
      'cx' => ('Productos CX vendidos', 'Detalle de productos tipo CX vendidos en $etiquetaPeriodo'),
      'recomendados' => (
        'Te recomendamos vender',
        'Lo que más vende la tienda y tienes en existencia, con cuántos vender de cada uno para llegar a la meta',
      ),
      _ => ('Productos más vendidos', 'Lo que más ha vendido $ambito en $etiquetaPeriodo'),
    };

    return Container(
      key: const ValueKey('mt_panel_catalogo'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      decoration: BoxDecoration(
        color: _pPapel,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: _pLinea),
        boxShadow: const [BoxShadow(color: Color(0x0A0F172A), blurRadius: 3, offset: Offset(0, 1))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Selector segmentado de pestañas
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(color: _pSuelo, borderRadius: BorderRadius.circular(13)),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final tb in tabs)
                    _BotonTabProducto(
                      key: ValueKey('mt_top_tab_${tb.id}'),
                      texto: tb.txt,
                      conteo: tb.n,
                      activo: tb.id == tab,
                      alTocar: () => alCambiarTab(tb.id),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Cabecera + selector de orden
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        titulo,
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _pTinta, letterSpacing: -0.2),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(subtitulo, style: TextStyle(fontSize: 12.5, color: _pGris, height: 1.35)),
                  ],
                ),
              ),
              if (tab != 'recomendados') ...[
                const SizedBox(width: 8),
                _SelectorOrdenProductos(
                  orden: orden,
                  alCambiar: alCambiarOrden,
                  prefijoKey: 'mt_top_ord',
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),

          if (tab == 'recomendados' && hayRec)
            ...constructorRecomendados(recRaw)
          else
            ..._construirCuerpoCatalogo(
              tab: tab,
              cat: cat,
              totTop: totTop,
              totCm: totCm,
              totCx: totCx,
              nombreMes: etiquetaPeriodo,
            ),
        ],
      ),
    );
  }

  List<Widget> _construirCuerpoCatalogo({
    required String tab,
    required Map<String, dynamic> cat,
    required Map<String, dynamic> totTop,
    required Map<String, dynamic> totCm,
    required Map<String, dynamic> totCx,
    required String nombreMes,
  }) {
    final totAct = tab == 'cm' ? totCm : (tab == 'cx' ? totCx : totTop);
    final cmcx = tablero['cmcx'] is Map ? aMapa(tablero['cmcx']) : null;
    final cmcxRef = tab == 'cm' && cmcx != null && cmcx['CM'] is Map
        ? aMapa(cmcx['CM'])
        : (tab == 'cx' && cmcx != null && cmcx['CX'] is Map ? aMapa(cmcx['CX']) : null);

    final fuente = aListaDeMapas(cat[tab]);
    final numProductos = aInt(totAct['productos']) > 0 ? aInt(totAct['productos']) : fuente.length;
    final montoRes = cmcxRef != null ? aNum(cmcxRef['monto']) : aNum(totAct['monto']);
    final udsRes = cmcxRef != null ? aNum(cmcxRef['unidades']) : aNum(totAct['unidades']);

    final ordenados = ordenarProductosMeta(fuente, orden);
    final visibles = ordenados.take(8).toList();
    final mostrarTipo = tab == 'mas_vendidos';

    return [
      Container(
        key: const ValueKey('mt_top_resumen'),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
        decoration: BoxDecoration(
          color: _pHueco,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _pLinea),
        ),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 10,
          runSpacing: 4,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (tab == 'cm' || tab == 'cx') ...[
                  TagTipoMeta(tab.toUpperCase()),
                  const SizedBox(width: 6),
                ],
                Text(
                  czUsd(montoRes),
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _pTinta, fontFeatures: _tabular),
                ),
              ],
            ),
            Text(
              '${metaCantidad(udsRes)} ${(udsRes - 1).abs() < 0.0005 ? 'unidad' : 'unidades'} · ${czPlural(numProductos, 'producto', 'productos')}',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: _pGris, fontFeatures: _tabular),
            ),
          ],
        ),
      ),
      const SizedBox(height: 6),
      if (ordenados.isEmpty)
        Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(color: _pHueco, borderRadius: BorderRadius.circular(16)),
          child: Column(
            children: [
              Text('Sin ventas registradas', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _pTinta)),
              const SizedBox(height: 2),
              Text(
                'No se han vendido productos ${tab == 'cm' ? 'CM ' : (tab == 'cx' ? 'CX ' : '')}en $nombreMes.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13.5, color: _pGris),
              ),
            ],
          ),
        )
      else ...[
        for (var i = 0; i < visibles.length; i++) ...[
          if (i > 0) Divider(height: 1, color: _pLinea),
          FilaProductoCatalogoMeta(
            x: visibles[i],
            indice: i,
            orden: orden,
            mostrarTipo: mostrarTipo,
            puedeVerFacturas: verFacturas,
            alTocar: () => alAbrirFacturasProducto(visibles[i]),
          ),
        ],
        if (ordenados.length > 8 || numProductos > visibles.length || ordenados.length > 3)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Material(
              color: _pHueco,
              borderRadius: BorderRadius.circular(13),
              child: InkWell(
                key: const ValueKey('mt_top_ver_todos'),
                borderRadius: BorderRadius.circular(13),
                onTap: () => alAbrirCatalogoCompleto(tab),
                child: Container(
                  height: 42,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(color: _pLinea),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          (ordenados.length > 8 || numProductos > visibles.length)
                              ? 'Ver listado completo (${czNumero(ordenados.length, 0)}) y buscar'
                              : 'Abrir en pantalla completa (${czNumero(ordenados.length, 0)})',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: _pAzul, fontFeatures: _tabular),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(Icons.chevron_right_rounded, size: 18, color: _pAzul),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    ];
  }
}

class _BotonTabProducto extends StatelessWidget {
  const _BotonTabProducto({
    super.key,
    required this.texto,
    required this.conteo,
    required this.activo,
    required this.alTocar,
  });

  final String texto;
  final int conteo;
  final bool activo;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 1.5),
      child: Material(
        color: activo ? _pPapel : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        elevation: activo ? 0.5 : 0,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: alTocar,
          child: Container(
            constraints: const BoxConstraints(minHeight: 36),
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  texto,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: activo ? _pTinta : _pGris,
                  ),
                ),
                const SizedBox(width: 5),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                  decoration: BoxDecoration(
                    color: activo ? _pAzulVelo : _pLinea,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    czNumero(conteo, 0),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: activo ? _pAzul : _pGris,
                      fontFeatures: _tabular,
                    ),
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

class _SelectorOrdenProductos extends StatelessWidget {
  const _SelectorOrdenProductos({
    required this.orden,
    required this.alCambiar,
    required this.prefijoKey,
  });

  final String orden;
  final ValueChanged<String> alCambiar;
  final String prefijoKey;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(color: _pSuelo, borderRadius: BorderRadius.circular(10)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final op in const [('monto', 'Por \$'), ('unidades', 'Por uds.')])
            Material(
              color: orden == op.$1 ? _pPapel : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                key: ValueKey('${prefijoKey}_${op.$1}'),
                borderRadius: BorderRadius.circular(8),
                onTap: () => alCambiar(op.$1),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                  child: Text(
                    op.$2,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: orden == op.$1 ? _pTinta : _pGris,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Abre la hoja modal a pantalla completa con buscador instantáneo, KPIs y listado completo de productos (`mas_vendidos` | `cm` | `cx`).
Future<void> abrirHojaProductosMeta(
  BuildContext context, {
  required Api api,
  required Map<String, dynamic> datos,
  required Map<String, dynamic> tablero,
  required String tipoInicial,
  required String ordenInicial,
  required bool verFacturas,
  required Map<String, Map<String, dynamic>> cacheFacturasProd,
  ValueChanged<String>? alCambiarOrdenGlobal,
}) {
  final tipo = (tipoInicial == 'cm' || tipoInicial == 'cx') ? tipoInicial : 'mas_vendidos';
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: _pPapel,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.9,
      child: _HojaProductosMeta(
        api: api,
        datos: datos,
        tablero: tablero,
        tipo: tipo,
        ordenInicial: ordenInicial,
        verFacturas: verFacturas,
        cacheFacturasProd: cacheFacturasProd,
        alCambiarOrdenGlobal: alCambiarOrdenGlobal,
      ),
    ),
  );
}

class _HojaProductosMeta extends StatefulWidget {
  const _HojaProductosMeta({
    required this.api,
    required this.datos,
    required this.tablero,
    required this.tipo,
    required this.ordenInicial,
    required this.verFacturas,
    required this.cacheFacturasProd,
    this.alCambiarOrdenGlobal,
  });

  final Api api;
  final Map<String, dynamic> datos;
  final Map<String, dynamic> tablero;
  final String tipo;
  final String ordenInicial;
  final bool verFacturas;
  final Map<String, Map<String, dynamic>> cacheFacturasProd;
  final ValueChanged<String>? alCambiarOrdenGlobal;

  @override
  State<_HojaProductosMeta> createState() => _HojaProductosMetaState();
}

class _HojaProductosMetaState extends State<_HojaProductosMeta> {
  final _buscarCtrl = TextEditingController();
  late String _orden;
  String _q = '';

  @override
  void initState() {
    super.initState();
    _orden = widget.ordenInicial;
  }

  @override
  void dispose() {
    _buscarCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cat = aMapa(widget.tablero['catalogo_mes']);
    final fuente = aListaDeMapas(cat[widget.tipo]);
    final tot = aMapa(aMapa(cat['totales'])[widget.tipo]);
    final cmcx = widget.tablero['cmcx'] is Map ? aMapa(widget.tablero['cmcx']) : null;
    final cmcxRef = widget.tipo == 'cm' && cmcx != null && cmcx['CM'] is Map
        ? aMapa(cmcx['CM'])
        : (widget.tipo == 'cx' && cmcx != null && cmcx['CX'] is Map ? aMapa(cmcx['CX']) : null);

    final montoTot = cmcxRef != null ? aNum(cmcxRef['monto']) : aNum(tot['monto']);
    final udsTot = cmcxRef != null ? aNum(cmcxRef['unidades']) : aNum(tot['unidades']);
    final prodTot = aInt(tot['productos']) > 0 ? aInt(tot['productos']) : fuente.length;

    final titulo = switch (widget.tipo) {
      'cm' => 'Productos CM vendidos',
      'cx' => 'Productos CX vendidos',
      _ => 'Productos más vendidos',
    };

    final todas = aBool(widget.datos['todas']);
    final nomTienda = todas ? 'Todas las tiendas' : txt(aMapa(widget.datos['tienda']), 'nombre');
    final titMes = txt(widget.datos, 'titulo');
    final mesCap = titMes.isEmpty ? '' : titMes[0].toUpperCase() + titMes.substring(1);

    var lista = ordenarProductosMeta(fuente, _orden);
    if (_q.trim().isNotEmpty) {
      final ql = _sinAcentos(_q.trim());
      lista = lista.where((x) => _sinAcentos(txt(x, 'nombre')).contains(ql)).toList();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(titulo, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: _pTinta)),
              ),
              if (nomTienda.isNotEmpty || mesCap.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    [if (nomTienda.isNotEmpty) nomTienda, if (mesCap.isNotEmpty) mesCap].join(' · '),
                    style: TextStyle(fontSize: 13, color: _pGris),
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: _FilaTresKpisMeta(
            kpis: [
              (etiqueta: 'Total vendido', valor: czUsd(montoTot)),
              (etiqueta: 'Unidades', valor: metaCantidad(udsTot)),
              (etiqueta: 'Productos', valor: czNumero(prodTot, 0)),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('mt_cat_buscar'),
                  controller: _buscarCtrl,
                  onChanged: (v) => setState(() => _q = v),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: 'Filtrar producto…',
                    prefixIcon: Icon(Icons.search_rounded, size: 20, color: _pGris),
                    suffixIcon: _q.isNotEmpty
                        ? IconButton(
                            icon: Icon(Icons.cancel_rounded, size: 18, color: _pGris),
                            onPressed: () {
                              _buscarCtrl.clear();
                              setState(() => _q = '');
                            },
                          )
                        : null,
                    filled: true,
                    fillColor: _pHueco,
                    contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: _pLinea)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: _pLinea)),
                    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: _pAzul, width: 1.6)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _SelectorOrdenProductos(
                orden: _orden,
                prefijoKey: 'mt_cat_ord',
                alCambiar: (nuevo) {
                  setState(() => _orden = nuevo);
                  widget.alCambiarOrdenGlobal?.call(nuevo);
                },
              ),
            ],
          ),
        ),
        if (widget.verFacturas)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
            child: Text(
              'Toca un producto para ver sus facturas y abrir el detalle',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _pGris),
            ),
          ),
        const Divider(height: 1),
        Expanded(
          child: lista.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _q.trim().isNotEmpty ? 'Sin coincidencias' : 'Sin productos',
                          style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: _pTinta),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _q.trim().isNotEmpty
                              ? 'Ningún producto coincide con «${_q.trim()}».'
                              : (widget.datos['es_mes'] != false
                                  ? 'No hay ventas en esta categoría este mes.'
                                  : 'No hay ventas en esta categoría en este período.'),
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 13.5, color: _pGris),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
                  itemCount: lista.length,
                  separatorBuilder: (_, __) => Divider(height: 1, color: _pLinea),
                  itemBuilder: (ctx, i) => FilaProductoCatalogoMeta(
                    x: lista[i],
                    indice: i,
                    orden: _orden,
                    mostrarTipo: widget.tipo == 'mas_vendidos',
                    puedeVerFacturas: widget.verFacturas,
                    alTocar: () => abrirHojaFacturasProductoMeta(
                      ctx,
                      api: widget.api,
                      datos: widget.datos,
                      producto: lista[i],
                      cache: widget.cacheFacturasProd,
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}

/// Abre la hoja «Facturas del producto» (`GET /mi-panel/meta-tienda/facturas?ubicacion=...&mes=...&variation_id=...`)
/// y permite tocar cualquier factura para ver su detalle completo con la línea del producto destacada (`Seleccionado`).
Future<void> abrirHojaFacturasProductoMeta(
  BuildContext context, {
  required Api api,
  required Map<String, dynamic> datos,
  required Map<String, dynamic> producto,
  required Map<String, Map<String, dynamic>> cache,
}) {
  final vid = aInt(producto['variation_id']);
  if (vid <= 0) return Future.value();
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: _pPapel,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.88,
      child: _HojaFacturasProductoMeta(
        api: api,
        datos: datos,
        producto: producto,
        cache: cache,
      ),
    ),
  );
}

class _HojaFacturasProductoMeta extends StatefulWidget {
  const _HojaFacturasProductoMeta({
    required this.api,
    required this.datos,
    required this.producto,
    required this.cache,
  });

  final Api api;
  final Map<String, dynamic> datos;
  final Map<String, dynamic> producto;
  final Map<String, Map<String, dynamic>> cache;

  @override
  State<_HojaFacturasProductoMeta> createState() => _HojaFacturasProductoMetaState();
}

class _HojaFacturasProductoMetaState extends State<_HojaFacturasProductoMeta> {
  final _buscarCtrl = TextEditingController();
  Map<String, dynamic>? _res;
  String? _error;
  bool _cargando = false;
  String _q = '';

  String get _ubicacion => aBool(widget.datos['todas']) ? 'todas' : txt(aMapa(widget.datos['tienda']), 'id');
  String get _periodo => txt(widget.datos, 'periodo');
  String get _mes => txt(widget.datos, 'mes');
  String get _desde => txt(widget.datos, 'desde');
  String get _hasta => txt(widget.datos, 'hasta');
  int get _vid => aInt(widget.producto['variation_id']);
  String get _claveCache => '$_periodo|$_desde|$_hasta|$_mes|$_ubicacion|$_vid';

  @override
  void initState() {
    super.initState();
    final guardado = widget.cache[_claveCache];
    if (guardado != null) {
      _res = guardado;
    } else {
      _cargar();
    }
  }

  @override
  void dispose() {
    _buscarCtrl.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final query = <String, String>{
        'ubicacion': _ubicacion,
        'mes': _mes,
        'variation_id': '$_vid',
      };
      if (_periodo.isNotEmpty && _periodo != 'mes') {
        query['periodo'] = _periodo;
        if (_desde.isNotEmpty) query['desde'] = _desde;
        if (_hasta.isNotEmpty) query['hasta'] = _hasta;
      }
      final r = exigirExito(await widget.api.get('/mi-panel/meta-tienda/facturas', query: query));
      if (!mounted) return;
      widget.cache[_claveCache] = r;
      setState(() {
        _res = r;
        _cargando = false;
      });
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.sinRed ? '${e.avisoCorto}. Inténtalo de nuevo.' : e.mensaje;
        _cargando = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final res = _res;
    final pInfo = res != null && res['producto'] is Map ? aMapa(res['producto']) : widget.producto;
    final nombreProd = txt(pInfo, 'nombre').isNotEmpty ? txt(pInfo, 'nombre') : txt(widget.producto, 'nombre');
    final imagenProd = txt(pInfo, 'imagen').isNotEmpty ? txt(pInfo, 'imagen') : txt(widget.producto, 'imagen');
    final montoP = res != null ? aNum(res['monto']) : aNum(widget.producto['monto']);
    final udsP = res != null ? aNum(res['unidades']) : aNum(widget.producto['unidades']);
    final totalFac = res != null ? aInt(res['total']) : 0;

    final todas = aBool(widget.datos['todas']);
    final nomTienda = todas ? 'Todas las tiendas' : txt(aMapa(widget.datos['tienda']), 'nombre');
    final titMes = txt(widget.datos, 'titulo');
    final mesCap = titMes.isEmpty ? '' : titMes[0].toUpperCase() + titMes.substring(1);

    final facturasTodas = res == null ? const <Map<String, dynamic>>[] : aListaDeMapas(res['facturas']);
    var facturas = facturasTodas;
    if (_q.trim().isNotEmpty) {
      final ql = _sinAcentos(_q.trim());
      facturas = facturasTodas.where((f) {
        return _sinAcentos(txt(f, 'numero')).contains(ql) ||
            _sinAcentos(txt(f, 'cliente')).contains(ql) ||
            _sinAcentos(txt(f, 'tienda')).contains(ql) ||
            _sinAcentos(txt(f, 'vendedor')).contains(ql);
      }).toList();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
          child: Semantics(
            header: true,
            child: Text('Facturas del producto', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: _pTinta)),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: _pHueco,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _pLinea),
            ),
            child: Row(
              children: [
                FotoProducto(imagenProd, lado: 54, nombre: nombreProd),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        nombreProd.isEmpty ? 'Producto' : nombreProd,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: _pTinta, height: 1.26),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [if (nomTienda.isNotEmpty) nomTienda, if (mesCap.isNotEmpty) mesCap].join(' · '),
                        style: TextStyle(fontSize: 12.5, color: _pGris),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: _FilaTresKpisMeta(
            kpis: [
              (etiqueta: 'Vendido prod.', valor: czUsd(montoP)),
              (etiqueta: 'Unidades', valor: metaCantidad(udsP)),
              (etiqueta: 'Facturas', valor: res == null ? '…' : czNumero(totalFac, 0)),
            ],
          ),
        ),
        if (res != null && aBool(res['parcial']))
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 0),
            child: Text(
              'Ves las facturas emitidas por ti o tu equipo.',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _pGris),
            ),
          ),
        if (res != null && facturasTodas.length >= 4)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
            child: TextField(
              key: const ValueKey('mt_pf_buscar'),
              controller: _buscarCtrl,
              onChanged: (v) => setState(() => _q = v),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'Buscar factura o cliente…',
                prefixIcon: Icon(Icons.search_rounded, size: 20, color: _pGris),
                suffixIcon: _q.isNotEmpty
                    ? IconButton(
                        icon: Icon(Icons.cancel_rounded, size: 18, color: _pGris),
                        onPressed: () {
                          _buscarCtrl.clear();
                          setState(() => _q = '');
                        },
                      )
                    : null,
                filled: true,
                fillColor: _pHueco,
                contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: _pLinea)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: _pLinea)),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: _pAzul, width: 1.6)),
              ),
            ),
          ),
        const SizedBox(height: 8),
        const Divider(height: 1),
        Expanded(
          child: _cargando && res == null
              ? const Center(child: CircularProgressIndicator())
              : (_error != null && res == null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: CargandoFicha(error: _error, alReintentar: _cargar),
                      ),
                    )
                  : (facturas.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _q.trim().isNotEmpty ? 'Ninguna factura coincide' : 'Sin facturas visibles',
                                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: _pTinta),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  _q.trim().isNotEmpty
                                      ? 'No hay resultados para «${_q.trim()}».'
                                      : 'No se encontraron facturas para este producto.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontSize: 13.5, color: _pGris),
                                ),
                              ],
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                          itemCount: facturas.length,
                          separatorBuilder: (_, __) => Divider(height: 1, color: _pLinea),
                          itemBuilder: (ctx, i) {
                            final f = facturas[i];
                            return _FilaFacturaDeProducto(
                              f: f,
                              mostrarTienda: todas,
                              alTocar: () => abrirHojaFactura(
                                ctx,
                                widget.api,
                                id: aInt(f['id']),
                                numero: txt(f, 'numero'),
                                ruta: '/mi-panel/meta-tienda/factura',
                                destacarProducto: nombreProd,
                              ),
                            );
                          },
                        ))),
        ),
      ],
    );
  }
}

class _FilaFacturaDeProducto extends StatelessWidget {
  const _FilaFacturaDeProducto({
    required this.f,
    required this.mostrarTienda,
    required this.alTocar,
  });

  final Map<String, dynamic> f;
  final bool mostrarTienda;
  final VoidCallback alTocar;

  static (String fecha, String hora) _partesFecha(String raw) {
    final dt = DateTime.tryParse(raw.replaceFirst(' ', 'T'));
    if (dt == null) return (raw.length >= 10 ? raw.substring(0, 10) : raw, '');
    final fTxt = '${dt.day} ${_mesesCortos[dt.month - 1]}';
    final h12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final min = dt.minute.toString().padLeft(2, '0');
    final ampm = dt.hour < 12 ? 'a. m.' : 'p. m.';
    return (fTxt, '$h12:$min $ampm');
  }

  @override
  Widget build(BuildContext context) {
    final (fCorta, hCorta) = _partesFecha(txt(f, 'fecha'));
    final estado = txt(f, 'estado');
    final estLbl = estado == 'due' ? 'Por cobrar' : (estado == 'partial' ? 'Abonada' : '');
    final partes = <String>[
      if (mostrarTienda && txt(f, 'tienda').isNotEmpty) txt(f, 'tienda'),
      if (txt(f, 'numero').isNotEmpty) 'N.º ${txt(f, 'numero')}',
      if (txt(f, 'pagos').isNotEmpty) txt(f, 'pagos'),
      if (txt(f, 'negociacion').isNotEmpty) txt(f, 'negociacion'),
      if (txt(f, 'vendedor').isNotEmpty) txt(f, 'vendedor'),
    ];
    final udsF = aNum(f['unidades_producto']);
    final udsLbl = '${metaCantidad(udsF)} ${(udsF - 1).abs() < 0.0005 ? 'ud.' : 'uds.'} × ${czUsd(f['precio_producto'])}';
    final montoProd = aNum(f['monto_producto']);
    final totalFac = aNum(f['total']);
    final otraLinea = (totalFac - montoProd).abs() >= 0.01;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: ValueKey('mt_pf_fac_${aInt(f['id'])}'),
        borderRadius: BorderRadius.circular(14),
        onTap: alTocar,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 11),
          child: Row(
            children: [
              SizedBox(
                width: 58,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      fCorta,
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: pal.tinta2, fontFeatures: _tabular),
                    ),
                    if (hCorta.isNotEmpty)
                      Text(
                        hCorta,
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: _pGris, fontFeatures: _tabular),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      txt(f, 'cliente').isEmpty ? 'Cliente' : txt(f, 'cliente'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: _pTinta),
                    ),
                    const SizedBox(height: 2),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: partes.join(' · ')),
                          if (estLbl.isNotEmpty) ...[
                            if (partes.isNotEmpty) const TextSpan(text: ' · '),
                            TextSpan(
                              text: estLbl,
                              style: TextStyle(fontWeight: FontWeight.w700, color: _pRojo),
                            ),
                          ],
                        ],
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: _pGris, height: 1.32, fontFeatures: _tabular),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    czUsd(montoProd),
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _pTinta, fontFeatures: _tabular),
                  ),
                  Text(
                    udsLbl,
                    style: TextStyle(fontSize: 11.8, fontWeight: FontWeight.w700, color: _pAzul, fontFeatures: _tabular),
                  ),
                  if (otraLinea)
                    Text(
                      'Fact. ${czUsd(totalFac)}',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: _pGris, fontFeatures: _tabular),
                    ),
                ],
              ),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right_rounded, size: 18, color: _pGris),
            ],
          ),
        ),
      ),
    );
  }
}

class _FilaTresKpisMeta extends StatelessWidget {
  const _FilaTresKpisMeta({required this.kpis});

  final List<({String etiqueta, String valor})> kpis;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: _pHueco,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _pLinea),
      ),
      child: Row(
        children: [
          for (var i = 0; i < kpis.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    kpis[i].etiqueta.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 0.3, color: _pGris),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    kpis[i].valor,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: _pTinta, fontFeatures: _tabular),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Hoja de Ranking de tiendas: muestra el nuevo diseño en USD con consolidado global, CM/CX y selector de orden
/// (`% Meta`, `Vendido $`, `CM $`, `CX $`), manteniendo compatibilidad limpia si un servidor antiguo solo envía `%`.
class HojaRankingTiendasMeta extends StatefulWidget {
  const HojaRankingTiendasMeta({
    super.key,
    required this.intro,
    required this.rk,
  });

  final String intro;
  final Map<String, dynamic> rk;

  @override
  State<HojaRankingTiendasMeta> createState() => _HojaRankingTiendasMetaState();
}

class _HojaRankingTiendasMetaState extends State<HojaRankingTiendasMeta> {
  final _lista = ScrollController();
  final _tuya = GlobalKey();
  String _orden = 'pct';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = _tuya.currentContext;
      if (!mounted || c == null || !_lista.hasClients) return;
      final antes = _lista.offset;
      Scrollable.ensureVisible(c, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
      if (_lista.offset > antes) {
        _lista.jumpTo(math.min(_lista.offset + 16, _lista.position.maxScrollExtent));
      }
    });
  }

  @override
  void dispose() {
    _lista.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rk = widget.rk;
    final estado = txt(rk, 'estado');
    final esperado = estado == 'en_curso' ? aNumONulo(rk['esperado']) : null;
    final filasOrig = aListaDeMapas(rk['filas']);
    final conMontos = rk['totales'] is Map || filasOrig.any((f) => f.containsKey('neto') || f.containsKey('meta'));

    final filas = List<Map<String, dynamic>>.from(filasOrig);
    if (conMontos) {
      filas.sort((a, b) {
        switch (_orden) {
          case 'neto':
            final c = aNum(b['neto']).compareTo(aNum(a['neto']));
            return c != 0 ? c : aInt(a['posicion']).compareTo(aInt(b['posicion']));
          case 'cm':
            final c = aNum(b['cm_monto']).compareTo(aNum(a['cm_monto']));
            return c != 0 ? c : aInt(a['posicion']).compareTo(aInt(b['posicion']));
          case 'cx':
            final c = aNum(b['cx_monto']).compareTo(aNum(a['cx_monto']));
            return c != 0 ? c : aInt(a['posicion']).compareTo(aInt(b['posicion']));
          default:
            return aInt(a['posicion']).compareTo(aInt(b['posicion']));
        }
      });
    }

    final iTuya = filas.indexWhere((f) => aBool(f['tuya']));

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Semantics(
            header: true,
            child: Text('Ranking de tiendas', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: _pTinta)),
          ),
        ),
        if (conMontos)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(color: _pSuelo, borderRadius: BorderRadius.circular(13)),
              child: Row(
                children: [
                  for (final op in const [
                    ('pct', '% Meta'),
                    ('neto', 'Vendido \$'),
                    ('cm', 'CM \$'),
                    ('cx', 'CX \$'),
                  ])
                    Expanded(
                      child: Material(
                        color: _orden == op.$1 ? _pPapel : Colors.transparent,
                        borderRadius: BorderRadius.circular(10),
                        child: InkWell(
                          key: ValueKey('mt_rk_ord_${op.$1}'),
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => setState(() => _orden = op.$1),
                          child: Container(
                            height: 35,
                            alignment: Alignment.center,
                            child: Text(
                              op.$2,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: _orden == op.$1 ? FontWeight.w800 : FontWeight.w700,
                                color: _orden == op.$1 ? _pTinta : _pGris,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        Flexible(
          child: SingleChildScrollView(
            controller: _lista,
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
                  child: Text(
                    widget.intro,
                    key: const ValueKey('mt_rk_intro'),
                    style: TextStyle(fontSize: 13.5, color: _pGris, height: 1.45, fontFeatures: _tabular),
                  ),
                ),
                if (conMontos) ...[
                  _TarjetaResumenGlobalRanking(rk: rk, filas: filasOrig, esperado: esperado),
                  const SizedBox(height: 12),
                ],
                for (var i = 0; i < filas.length; i++)
                  Padding(
                    key: i == iTuya ? _tuya : null,
                    padding: EdgeInsets.only(bottom: conMontos ? 10 : 2),
                    child: conMontos
                        ? _TarjetaRankingTiendaUsd(
                            f: filas[i],
                            indiceVisual: i + 1,
                            orden: _orden,
                            estado: estado,
                            esperado: esperado,
                          )
                        : _FilaRankingClasica(
                            f: filas[i],
                            estado: estado,
                            esperado: esperado,
                          ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _TarjetaResumenGlobalRanking extends StatelessWidget {
  const _TarjetaResumenGlobalRanking({
    required this.rk,
    required this.filas,
    required this.esperado,
  });

  final Map<String, dynamic> rk;
  final List<Map<String, dynamic>> filas;
  final double? esperado;

  @override
  Widget build(BuildContext context) {
    final totRaw = rk['totales'] is Map ? aMapa(rk['totales']) : <String, dynamic>{};
    final nTiendas = aInt(totRaw['tiendas']) > 0 ? aInt(totRaw['tiendas']) : filas.length;
    final lograron = totRaw.containsKey('lograron')
        ? aInt(totRaw['lograron'])
        : filas.where((f) => aBool(f['llego'])).length;
    final totNeto = totRaw.containsKey('neto')
        ? aNum(totRaw['neto'])
        : filas.fold<double>(0, (a, f) => a + aNum(f['neto']));
    final totMeta = totRaw.containsKey('meta')
        ? aNum(totRaw['meta'])
        : filas.fold<double>(0, (a, f) => a + aNum(f['meta']));
    final totPct = totRaw['pct'] != null
        ? math.max(0.0, aNum(totRaw['pct']))
        : (totMeta > 0 ? math.max(0.0, totNeto / totMeta * 100) : 0.0);
    final cmMonto = totRaw.containsKey('cm_monto')
        ? aNum(totRaw['cm_monto'])
        : filas.fold<double>(0, (a, f) => a + aNum(f['cm_monto']));
    final cmUds = totRaw.containsKey('cm_unidades')
        ? aNum(totRaw['cm_unidades'])
        : filas.fold<double>(0, (a, f) => a + aNum(f['cm_unidades']));
    final cxMonto = totRaw.containsKey('cx_monto')
        ? aNum(totRaw['cx_monto'])
        : filas.fold<double>(0, (a, f) => a + aNum(f['cx_monto']));
    final cxUds = totRaw.containsKey('cx_unidades')
        ? aNum(totRaw['cx_unidades'])
        : filas.fold<double>(0, (a, f) => a + aNum(f['cx_unidades']));

    final e = esperado;

    return Container(
      key: const ValueKey('mt_rk_resumen'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _pHueco,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _pLinea),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'CONSOLIDADO · ${czPlural(nTiendas, 'TIENDA', 'TIENDAS')}',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.4, color: _pGris, fontFeatures: _tabular),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: lograron > 0 ? _pVerdeVelo : _pPapel,
                  borderRadius: BorderRadius.circular(999),
                  border: lograron > 0 ? null : Border.all(color: _pLinea),
                ),
                child: Text(
                  '$lograron de $nTiendas en meta',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: lograron > 0 ? _pVerde : pal.tinta2,
                    fontFeatures: _tabular,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(child: MontoCz(totNeto, tamano: 26, color: _pTinta)),
              if (totMeta > 0)
                Text(
                  '${metaPct(totPct)} %',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.tinta2, fontFeatures: _tabular),
                ),
            ],
          ),
          if (totMeta > 0)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                'de ${metaUsd0(totMeta)} de meta total'
                '${totNeto + 0.004 < totMeta ? ' · faltan ${metaFaltaTxt(totMeta - totNeto)}' : ' · ¡meta global superada!'}',
                style: TextStyle(fontSize: 12.5, color: _pGris, fontFeatures: _tabular),
              ),
            ),
          const SizedBox(height: 10),
          SizedBox(
            height: 8,
            child: LayoutBuilder(
              builder: (_, caja) => Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: _pLinea, borderRadius: BorderRadius.circular(999)),
                    ),
                  ),
                  Container(
                    width: caja.maxWidth * math.min(100, totPct) / 100,
                    decoration: BoxDecoration(
                      color: totPct >= 100 ? _pVerdeVivo : _pAzul,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  if (e != null)
                    Positioned(
                      left: caja.maxWidth * math.min(100, math.max(0, e)) / 100 - 1,
                      top: -3,
                      bottom: -3,
                      child: Container(width: 2, decoration: BoxDecoration(color: _pRaya, borderRadius: BorderRadius.circular(1))),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 11),
          Row(
            children: [
              Expanded(
                child: _MosaicoCmcxResumen(
                  tipo: 'CM',
                  titulo: 'Total CM',
                  monto: cmMonto,
                  unidades: cmUds,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _MosaicoCmcxResumen(
                  tipo: 'CX',
                  titulo: 'Total CX',
                  monto: cxMonto,
                  unidades: cxUds,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MosaicoCmcxResumen extends StatelessWidget {
  const _MosaicoCmcxResumen({
    required this.tipo,
    required this.titulo,
    required this.monto,
    required this.unidades,
  });

  final String tipo;
  final String titulo;
  final double monto;
  final double unidades;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      decoration: BoxDecoration(
        color: _pPapel,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: _pLinea),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              TagTipoMeta(tipo),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  titulo,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: _pGris),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            czUsd(monto),
            style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: _pTinta, fontFeatures: _tabular),
          ),
          Text(
            '${metaCantidad(unidades)} ${(unidades - 1).abs() < 0.0005 ? 'vendido' : 'vendidos'}',
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: _pGris, fontFeatures: _tabular),
          ),
        ],
      ),
    );
  }
}

class _TarjetaRankingTiendaUsd extends StatelessWidget {
  const _TarjetaRankingTiendaUsd({
    required this.f,
    required this.indiceVisual,
    required this.orden,
    required this.estado,
    required this.esperado,
  });

  final Map<String, dynamic> f;
  final int indiceVisual;
  final String orden;
  final String estado;
  final double? esperado;

  @override
  Widget build(BuildContext context) {
    final posMeta = aInt(f['posicion']);
    final puesto = orden == 'pct' ? posMeta : indiceVisual;
    final pct = math.max(0.0, aNumONulo(f['pct']) ?? 0).toDouble();
    final llego = aBool(f['llego']);
    final tuya = aBool(f['tuya']);
    final e = esperado;
    final enRitmo = e != null && pct >= e;
    final medalla = puesto >= 1 && puesto <= 3 ? _pMedallas[puesto - 1] : null;
    final quieto = MediaQuery.of(context).disableAnimations;

    final neto = aNum(f['neto']);
    final meta = aNum(f['meta']);
    final falta = aNum(f['falta']) > 0 ? aNum(f['falta']) : math.max(0.0, meta - neto);
    final superado = aNum(f['superado']);
    final cmMonto = aNum(f['cm_monto']);
    final cmUds = aNum(f['cm_unidades']);
    final cxMonto = aNum(f['cx_monto']);
    final cxUds = aNum(f['cx_unidades']);

    final subPartes = <String>[
      if (orden != 'pct' && posMeta > 0) 'Puesto #$posMeta en % meta',
      if (!llego && estado == 'en_curso' && aNumONulo(f['ritmo_pct']) != null && aNum(f['ritmo_pct']) >= 1)
        'Al ritmo que va, cierra en ${metaPct(aNum(f['ritmo_pct']))} %',
      if (estado == 'en_curso' && aNum(f['hoy_neto']) > 0.004)
        'Hoy ${czUsd(f['hoy_neto'])}'
      else if (aInt(f['facturas']) > 0)
        czPlural(aInt(f['facturas']), 'factura', 'facturas'),
    ];

    final (valPrincipal, valSec, esPct) = switch (orden) {
      'neto' => (czUsd(neto), '${metaPct(pct)} % de ${metaUsd0(meta)}', false),
      'cm' => (czUsd(cmMonto), '${metaCantidad(cmUds)} CM · ${metaPct(pct)} % meta', false),
      'cx' => (czUsd(cxMonto), '${metaCantidad(cxUds)} CX · ${metaPct(pct)} % meta', false),
      _ => ('${metaPct(pct)}%', czUsd(neto), true),
    };

    final fondoTarjeta = tuya
        ? _pTuyaFondo
        : (llego
            ? pal.claro(const Color(0xFFF4FBF7))
            : (puesto == 1 ? pal.claro(const Color(0xFFFFFDF5)) : _pHueco));
    final bordeTarjeta = tuya
        ? _pTuyaBorde
        : (llego
            ? pal.claro(const Color(0xFFBBF7D0))
            : (puesto == 1 ? pal.claro(const Color(0xFFFDE68A)) : _pLinea));

    return Container(
      key: ValueKey('mt_rk_${aInt(f['id'])}'),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: fondoTarjeta,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: bordeTarjeta, width: tuya || puesto == 1 ? 1.4 : 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: medalla?.$1 ?? _pPapel,
                  shape: BoxShape.circle,
                  border: medalla == null ? Border.all(color: _pLinea) : null,
                ),
                child: Text(
                  '$puesto',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: medalla?.$2 ?? _pGris, fontFeatures: _tabular),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          txt(f, 'nombre'),
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _pTinta, height: 1.25),
                        ),
                        if (tuya)
                          Container(
                            key: const ValueKey('mt_rk_tuya'),
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(color: _pAzul, borderRadius: BorderRadius.circular(999)),
                            child: const Text('Tu tienda', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white)),
                          ),
                        if (llego)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(color: _pVerdeVelo, borderRadius: BorderRadius.circular(999)),
                            child: Text('Llegó a su meta', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: _pVerde)),
                          )
                        else if (enRitmo)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(color: _pAzulVelo, borderRadius: BorderRadius.circular(999)),
                            child: Text('Al ritmo', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: _pAzul)),
                          ),
                      ],
                    ),
                    if (subPartes.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(
                          subPartes.join(' · '),
                          style: TextStyle(fontSize: 12, color: _pGris, fontFeatures: _tabular),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    valPrincipal,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                      color: esPct && llego ? _pVerde : _pTinta,
                      fontFeatures: _tabular,
                    ),
                  ),
                  Text(
                    valSec,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _pGris, fontFeatures: _tabular),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 8,
            child: LayoutBuilder(
              builder: (_, caja) => Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: _pLinea, borderRadius: BorderRadius.circular(999)),
                    ),
                  ),
                  TweenAnimationBuilder<double>(
                    tween: Tween<double>(begin: quieto ? pct : 0, end: pct),
                    duration: quieto ? Duration.zero : const Duration(milliseconds: 500),
                    curve: Curves.easeOutCubic,
                    builder: (_, v, __) => Container(
                      width: caja.maxWidth * math.min(100, v) / 100,
                      decoration: BoxDecoration(
                        color: llego ? _pVerdeVivo : (enRitmo ? _pAzul : _pTinta),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                  if (e != null)
                    Positioned(
                      left: caja.maxWidth * math.min(100, math.max(0, e)) / 100 - 1,
                      top: -3,
                      bottom: -3,
                      child: Container(width: 2, decoration: BoxDecoration(color: _pRaya, borderRadius: BorderRadius.circular(1))),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: _pPapel,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _pLinea),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('VENDIDO', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 0.3, color: _pGris)),
                    Text(czUsd(neto), style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: _pTinta, fontFeatures: _tabular)),
                  ],
                ),
                const SizedBox(height: 2),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: 'Meta ${metaUsd0(meta)} · '),
                      if (llego)
                        TextSpan(
                          text: superado > 0.5 ? '+${metaUsd0(superado)} sobre meta' : 'Meta completada',
                          style: TextStyle(fontWeight: FontWeight.w700, color: _pVerde),
                        )
                      else
                        TextSpan(text: 'Faltan ${metaFaltaTxt(falta)}'),
                    ],
                  ),
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: _pGris, fontFeatures: _tabular),
                ),
              ],
            ),
          ),
          const SizedBox(height: 7),
          Row(
            children: [
              Expanded(
                child: _MosaicoCmcxResumen(
                  tipo: 'CM',
                  titulo: 'Vendido',
                  monto: cmMonto,
                  unidades: cmUds,
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: _MosaicoCmcxResumen(
                  tipo: 'CX',
                  titulo: 'Vendido',
                  monto: cxMonto,
                  unidades: cxUds,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Respaldo para payloads antiguos de `ranking` sin montos en USD (conserva compatibilidad con servidores previos).
class _FilaRankingClasica extends StatelessWidget {
  const _FilaRankingClasica({
    required this.f,
    required this.estado,
    required this.esperado,
  });

  final Map<String, dynamic> f;
  final String estado;
  final double? esperado;

  @override
  Widget build(BuildContext context) {
    final puesto = aInt(f['posicion']);
    final pct = math.max(0.0, aNumONulo(f['pct']) ?? 0).toDouble();
    final llego = aBool(f['llego']);
    final tuya = aBool(f['tuya']);
    final sub = metaRankingSub(f, estado);
    final medalla = puesto >= 1 && puesto <= 3 ? _pMedallas[puesto - 1] : null;
    final quieto = MediaQuery.of(context).disableAnimations;
    final e = esperado;

    return Semantics(
      label: 'Puesto $puesto: ${txt(f, 'nombre')}${tuya ? ', tu tienda' : ''}, ${metaPct(pct)} por ciento de su meta${sub.isEmpty ? '' : '. $sub'}',
      excludeSemantics: true,
      child: Container(
        key: ValueKey('mt_rk_${aInt(f['id'])}'),
        padding: const EdgeInsets.fromLTRB(10, 11, 10, 11),
        decoration: BoxDecoration(
          color: tuya ? _pTuyaFondo : null,
          borderRadius: BorderRadius.circular(16),
          border: tuya ? Border.all(color: pal.claro(const Color(0xFFBFDBFE))) : null,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: medalla == null ? null : BoxDecoration(color: medalla.$1, shape: BoxShape.circle),
              child: Text('$puesto', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: medalla?.$2 ?? _pRaya, fontFeatures: _tabular)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Row(
                      children: [
                        Expanded(child: Text(txt(f, 'nombre'), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _pTinta, height: 1.25))),
                        if (tuya) ...[
                          const SizedBox(width: 8),
                          Container(
                            key: const ValueKey('mt_rk_tuya'),
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                            decoration: BoxDecoration(color: _pAzulVelo, borderRadius: BorderRadius.circular(999)),
                            child: Text('Tu tienda', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: _pAzul)),
                          ),
                        ],
                        const SizedBox(width: 8),
                        Text.rich(
                          TextSpan(children: [
                            TextSpan(text: metaPct(pct), style: const TextStyle(fontSize: 17, letterSpacing: -0.2)),
                            const TextSpan(text: '%', style: TextStyle(fontSize: 12)),
                          ]),
                          style: TextStyle(fontWeight: FontWeight.w800, color: llego ? _pVerde : _pTinta, fontFeatures: _tabular),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 8,
                    child: LayoutBuilder(
                      builder: (_, caja) => Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(color: _pLinea, borderRadius: BorderRadius.circular(4)))),
                          TweenAnimationBuilder<double>(
                            tween: Tween<double>(begin: quieto ? pct : 0, end: pct),
                            duration: quieto ? Duration.zero : const Duration(milliseconds: 600),
                            curve: Curves.easeOutCubic,
                            builder: (_, v, __) => Container(
                              width: caja.maxWidth * math.min(100, v) / 100,
                              decoration: BoxDecoration(color: llego ? _pVerdeVivo : _pTinta, borderRadius: BorderRadius.circular(4)),
                            ),
                          ),
                          if (e != null)
                            Positioned(
                              left: caja.maxWidth * math.min(100, math.max(0, e)) / 100 - 1,
                              top: -3,
                              bottom: -3,
                              child: Container(width: 2, decoration: BoxDecoration(color: _pRaya, borderRadius: BorderRadius.circular(1))),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (sub.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        sub,
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.35,
                          color: llego ? _pVerde : _pGris,
                          fontWeight: llego ? FontWeight.w700 : FontWeight.w400,
                          fontFeatures: _tabular,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
