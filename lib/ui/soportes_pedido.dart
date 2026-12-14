import 'package:flutter/material.dart';

import '../modelos/fichas.dart';
import '../modelos/util.dart';
import '../pantallas/visor_imagenes.dart';
import 'apariencia.dart';
import 'ficha_comun.dart';

class _FotoSoporte {
  const _FotoSoporte({
    required this.etapa,
    required this.label,
    required this.corto,
    required this.url,
    required this.mini,
    required this.quien,
    required this.fecha,
  });

  final String etapa;
  final String label;
  final String corto;
  final String url;
  final String mini;
  final String quien;
  final String fecha;

  String get tituloVisor => [label, quien, fecha].where((x) => x.isNotEmpty).join(' · ');
}

class _GrupoSoporte {
  const _GrupoSoporte({
    required this.etapa,
    required this.label,
    required this.corto,
    required this.icono,
    required this.tono,
    required this.fotos,
  });

  final String etapa;
  final String label;
  final String corto;
  final String icono;
  final String tono;
  final List<_FotoSoporte> fotos;
}

const _metaEtapas = <({String etapa, String label, String corto, String icono, String tono})>[
  (etapa: 'factura', label: 'Factura de predespacho (almacén)', corto: 'Factura alm.', icono: '🧾', tono: 'ambar'),
  (etapa: 'apartado', label: 'Fotos de predespacho (almacén)', corto: 'Predespacho', icono: '📦', tono: 'azul'),
  (etapa: 'problema_almacen', label: 'Problema reportado en almacén', corto: 'Problema alm.', icono: '⚠️', tono: 'rojo'),
  (etapa: 'carga', label: 'Carga del chofer', corto: 'Carga chofer', icono: '🚚', tono: 'cian'),
  (etapa: 'cliente_ausente', label: 'Lugar cerrado / Cliente no contestó', corto: 'Cerrado/Ausente', icono: '🔒', tono: 'ambar'),
  (etapa: 'no_entrega', label: 'Evidencia de no entrega', corto: 'No entrega', icono: '🚫', tono: 'rojo'),
  (etapa: 'entregado', label: 'Fotos de la entrega', corto: 'Entrega', icono: '🏁', tono: 'verde'),
  (etapa: 'firmada', label: 'Factura firmada por el cliente', corto: 'Firmada', icono: '✍️', tono: 'verde'),
];

/// Soportes fotográficos compactos de todos los procesos cumplidos de un pedido o transferencia
/// (predespacho, carga del chofer, entrega, factura firmada y novedades).
class SoportesDelPedido extends StatefulWidget {
  const SoportesDelPedido({
    super.key,
    this.soportes = const [],
    this.fotos = const {},
    this.fotosMini = const {},
    this.entregado = false,
    this.esComodato = false,
    this.esPop = false,
    this.esTraslado = false,
    this.compacto = false,
    this.enHoja = false,
    this.margen = const EdgeInsets.only(top: 12),
  });

  final List<Map<String, dynamic>> soportes;
  final Map<String, dynamic> fotos;
  final Map<String, dynamic> fotosMini;
  final bool entregado;
  final bool esComodato;
  final bool esPop;
  final bool esTraslado;
  final bool compacto;
  final bool enHoja;
  final EdgeInsetsGeometry margen;

  @override
  State<SoportesDelPedido> createState() => _SoportesDelPedidoState();
}

class _SoportesDelPedidoState extends State<SoportesDelPedido> {
  String _filtro = 'todas';

  List<_GrupoSoporte> _grupos() {
    final res = <_GrupoSoporte>[];
    if (widget.soportes.isNotEmpty) {
      for (final s in widget.soportes) {
        final etapa = txt(s, 'etapa');
        final rawFotos = aListaDeMapas(s['fotos']);
        if (rawFotos.isEmpty) continue;
        var label = txt(s, 'label');
        var corto = txt(s, 'corto');
        if (etapa == 'firmada' && widget.esTraslado) {
          label = 'Factura del traslado firmada';
          corto = 'Firmada';
        } else if (etapa == 'firmada' && widget.esComodato) {
          label = 'Contrato de comodato firmado';
          corto = 'Contrato firm.';
        }
        if (label.isEmpty) label = corto.isEmpty ? 'Soporte' : corto;
        if (corto.isEmpty) corto = label;
        final fotos = <_FotoSoporte>[];
        for (final f in rawFotos) {
          final url = urlDelSitio(txt(f, 'url'));
          if (url.isEmpty) continue;
          final mini = urlDelSitio(txt(f, 'mini').isEmpty ? txt(f, 'url') : txt(f, 'mini'));
          fotos.add(_FotoSoporte(
            etapa: etapa,
            label: label,
            corto: corto,
            url: url,
            mini: mini.isEmpty ? url : mini,
            quien: txt(f, 'quien'),
            fecha: txt(f, 'fecha'),
          ));
        }
        if (fotos.isEmpty) continue;
        res.add(_GrupoSoporte(
          etapa: etapa,
          label: label,
          corto: corto,
          icono: txt(s, 'icono').isEmpty ? '📷' : txt(s, 'icono'),
          tono: txt(s, 'tono'),
          fotos: fotos,
        ));
      }
      if (res.isNotEmpty) return res;
    }

    for (final m in _metaEtapas) {
      final raw = widget.fotos[m.etapa];
      final urls = (raw is List ? raw : const []).map(aTexto).where((u) => u.isNotEmpty).toList();
      if (urls.isEmpty) continue;
      final rawMini = widget.fotosMini[m.etapa];
      final minis = (rawMini is List ? rawMini : const []).map(aTexto).where((u) => u.isNotEmpty).toList();
      var label = m.label;
      var corto = m.corto;
      if (m.etapa == 'firmada' && widget.esTraslado) {
        label = 'Factura del traslado firmada';
        corto = 'Firmada';
      } else if (m.etapa == 'firmada' && widget.esComodato) {
        label = 'Contrato de comodato firmado';
        corto = 'Contrato firm.';
      }
      final fotos = <_FotoSoporte>[];
      for (var i = 0; i < urls.length; i++) {
        final u = urlDelSitio(urls[i]);
        final um = i < minis.length ? urlDelSitio(minis[i]) : u;
        fotos.add(_FotoSoporte(
          etapa: m.etapa,
          label: label,
          corto: corto,
          url: u,
          mini: um.isEmpty ? u : um,
          quien: '',
          fecha: '',
        ));
      }
      res.add(_GrupoSoporte(
        etapa: m.etapa,
        label: label,
        corto: corto,
        icono: m.icono,
        tono: m.tono,
        fotos: fotos,
      ));
    }
    return res;
  }

  ({Color fondo, Color borde, Color texto}) _coloresTono(String tono) {
    return switch (tono) {
      'verde' => (fondo: pal.claro(const Color(0xFFF0FDF4)), borde: pal.claro(const Color(0xFFBBF7D0)), texto: pal.oscuro(const Color(0xFF15803D))),
      'cian' => (fondo: pal.claro(const Color(0xFFECFEFF)), borde: pal.claro(const Color(0xFFA5F3FC)), texto: pal.oscuro(const Color(0xFF0E7490))),
      'azul' => (fondo: pal.claro(const Color(0xFFEFF6FF)), borde: pal.claro(const Color(0xFFBFDBFE)), texto: pal.oscuro(const Color(0xFF1D4ED8))),
      'ambar' => (fondo: pal.claro(const Color(0xFFFFFBEB)), borde: pal.claro(const Color(0xFFFDE68A)), texto: pal.oscuro(const Color(0xFFB45309))),
      'rojo' => (fondo: pal.claro(const Color(0xFFFEF2F2)), borde: pal.claro(const Color(0xFFFECACA)), texto: pal.oscuro(const Color(0xFFB91C1C))),
      _ => (fondo: pal.tarjeta, borde: pal.borde, texto: pal.tinta2),
    };
  }

  @override
  Widget build(BuildContext context) {
    final grupos = _grupos();
    final totalFotos = grupos.fold<int>(0, (acc, g) => acc + g.fotos.length);
    if (totalFotos == 0 && !widget.entregado) return const SizedBox.shrink();

    final filtroActivo = _filtro == 'todas' || grupos.any((g) => g.etapa == _filtro) ? _filtro : 'todas';
    final tieneFirmada = grupos.any((g) => g.etapa == 'firmada');
    final faltaFirmada = widget.entregado && !widget.esPop && !tieneFirmada;
    final lado = widget.enHoja ? 76.0 : (widget.compacto ? 58.0 : 74.0);
    final resTxt = totalFotos > 0
        ? '$totalFotos ${totalFotos == 1 ? 'foto' : 'fotos'} · ${grupos.length} ${grupos.length == 1 ? 'etapa' : 'etapas'}'
        : 'Sin fotos';

    final visibles = <_FotoSoporte>[];
    final itemsTira = <Widget>[];
    final gruposVisibles = filtroActivo == 'todas' ? grupos : grupos.where((g) => g.etapa == filtroActivo).toList();
    for (var gi = 0; gi < gruposVisibles.length; gi++) {
      final g = gruposVisibles[gi];
      if (gi > 0) {
        itemsTira.add(Container(
          width: 1,
          height: lado - 16,
          margin: const EdgeInsets.symmetric(horizontal: 2),
          color: pal.claro(const Color(0xFFCBD5E1)),
        ));
      }
      for (final f in g.fotos) {
        final idx = visibles.length;
        visibles.add(f);
        itemsTira.add(_MiniaturaSoporte(
          key: ValueKey('sop_foto_${f.etapa}_$idx'),
          foto: f,
          lado: lado,
          compacto: widget.compacto,
          alTocar: () => verImagenes(
            context,
            [for (final x in visibles) NetworkImage(x.url)],
            inicial: idx,
            titulos: [for (final x in visibles) x.tituloVisor],
          ),
        ));
      }
    }

    return Container(
      key: const ValueKey('soportes_del_pedido'),
      margin: widget.margen,
      padding: widget.enHoja
          ? const EdgeInsets.fromLTRB(14, 12, 14, 12)
          : EdgeInsets.fromLTRB(widget.compacto ? 10 : 12, widget.compacto ? 9 : 10, widget.compacto ? 10 : 12, widget.compacto ? 9 : 10),
      decoration: BoxDecoration(
        color: widget.enHoja ? pal.tarjeta : pal.superficie,
        borderRadius: BorderRadius.circular(widget.enHoja ? 16 : 12),
        border: Border.all(color: pal.borde),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              runSpacing: 4,
              children: [
                Text(
                  widget.enHoja ? '📷 Soportes de todos los procesos' : '📷 SOPORTES DEL PROCESO',
                  style: TextStyle(
                    fontSize: widget.enHoja ? 13 : (widget.compacto ? 11 : 11.5),
                    fontWeight: FontWeight.w800,
                    color: widget.enHoja ? pal.tinta : pal.oscuro(const Color(0xFF334155)),
                    letterSpacing: widget.enHoja ? -0.1 : 0.4,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: widget.enHoja ? pal.superficie : pal.tarjeta,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: pal.borde),
                  ),
                  child: Text(
                    resTxt,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: pal.gris,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (grupos.length > 1 || faltaFirmada) ...[
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  if (grupos.length > 1)
                    _PillFiltro(
                      key: const ValueKey('sop_pill_todas'),
                      texto: 'Todo $totalFotos',
                      activo: filtroActivo == 'todas',
                      fondo: pal.tarjeta,
                      borde: pal.borde,
                      colorTexto: pal.tinta2,
                      alTocar: () => setState(() => _filtro = 'todas'),
                    ),
                  for (final g in grupos) ...[
                    if (grupos.length > 1 || g != grupos.first) const SizedBox(width: 6),
                    Builder(builder: (_) {
                      final col = _coloresTono(g.tono);
                      final activo = grupos.length == 1 || filtroActivo == g.etapa;
                      return _PillFiltro(
                        key: ValueKey('sop_pill_${g.etapa}'),
                        texto: '${g.icono} ${g.corto} ${g.fotos.length}',
                        activo: activo,
                        fondo: col.fondo,
                        borde: col.borde,
                        colorTexto: col.texto,
                        alTocar: () => setState(() => _filtro = g.etapa),
                      );
                    }),
                  ],
                  if (faltaFirmada) ...[
                    if (grupos.isNotEmpty) const SizedBox(width: 6),
                    Container(
                      key: const ValueKey('sop_pill_sin_firmada'),
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: pal.claro(const Color(0xFFF1F5F9)),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: pal.claro(const Color(0xFFCBD5E1))),
                      ),
                      child: Text(
                        '✍️ ${widget.esTraslado ? 'Sin factura del traslado firmada' : (widget.esComodato ? 'Sin contrato firmado' : 'Sin factura firmada')}',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: pal.gris),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 8),
          if (itemsTira.isNotEmpty)
            SizedBox(
              height: lado,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: itemsTira.length,
                separatorBuilder: (_, __) => const SizedBox(width: 6),
                itemBuilder: (_, i) => itemsTira[i],
              ),
            )
          else
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              decoration: BoxDecoration(
                color: pal.tarjeta,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: pal.borde),
              ),
              child: Text(
                'Este pedido no tiene soportes fotográficos registrados.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: pal.gris),
              ),
            ),
        ],
      ),
    );
  }
}

class _PillFiltro extends StatelessWidget {
  const _PillFiltro({
    super.key,
    required this.texto,
    required this.activo,
    required this.fondo,
    required this.borde,
    required this.colorTexto,
    required this.alTocar,
  });

  final String texto;
  final bool activo;
  final Color fondo;
  final Color borde;
  final Color colorTexto;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: alTocar,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: activo ? pal.tinta : fondo,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: activo ? pal.tinta : borde),
        ),
        child: Text(
          texto,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: activo ? pal.tarjeta : colorTexto,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}

class _MiniaturaSoporte extends StatelessWidget {
  const _MiniaturaSoporte({
    super.key,
    required this.foto,
    required this.lado,
    required this.compacto,
    required this.alTocar,
  });

  final _FotoSoporte foto;
  final double lado;
  final bool compacto;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: alTocar,
      child: Container(
        width: lado,
        height: lado,
        decoration: BoxDecoration(
          color: pal.claro(const Color(0xFFE2E8F0)),
          borderRadius: BorderRadius.circular(compacto ? 9 : 10),
          border: Border.all(color: pal.claro(const Color(0xFFCBD5E1))),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            FotoDeRed(foto.mini, ancho: lado, alto: lado),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: EdgeInsets.fromLTRB(4, compacto ? 10 : 12, 4, 3),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [Color(0xDC0F172A), Color(0x000F172A)],
                  ),
                ),
                child: Text(
                  foto.corto,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: compacto ? 9 : 9.5,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    height: 1.1,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
