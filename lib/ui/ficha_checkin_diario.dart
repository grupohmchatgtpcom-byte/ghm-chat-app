import 'package:flutter/material.dart';

import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../pantallas/visor_imagenes.dart';
import 'apariencia.dart';
import 'ficha_comun.dart';

/// El check-in diario de un vehículo (31 oct 2026), como lo pinta la web (`renderizarTarjetaCheckinDiario` de
/// `chat/index.blade.php`, la ficha `checkin_diario`):
/// - la cabecera con «⚠️ N por revisar» en rojo o «✅ Todo bien» en verde;
/// - el carro en grande, con la placa en su pastilla;
/// - las respuestas con foto en una cuadrícula de 2 columnas de fotos cuadradas, y si quedan impares la última a lo
///   ancho, cada una con la pregunta y la respuesta encima sobre un degradado; si `mal`, un aro rojo y «⚠️ Revisar»;
/// - las respuestas sin foto en filas «pregunta … respuesta» (en rojo si `mal`);
/// - abajo, la descripción (8efc1452 de la web): lo que hay por revisar o «Todo en orden», la observación con su
///   título, y quién lo revisó, la fecha, las respuestas y las fotos.
///
/// Tocar una foto abre el visor con todas, cada una con su «Pregunta: respuesta». No tiene «Ver ficha completa»:
/// `ajax/ficha_info` solo sirve trámites. Las fotos son rutas relativas al sitio, como las de la visita.
class TarjetaCheckinDiario extends StatelessWidget {
  const TarjetaCheckinDiario({super.key, required this.ficha});

  final FichaAccion ficha;

  static const _azul = Color(0xFF1E3A8A);

  /// La respuesta como se lee: la escrita, o «Foto» si solo trae la foto.
  static String textoDe(Map<String, dynamic> r) => txt(r, 'r').isNotEmpty ? txt(r, 'r') : (txt(r, 'foto').isNotEmpty ? 'Foto' : '—');

  @override
  Widget build(BuildContext context) {
    final s = ficha.snapshot;
    final resp = aListaDeMapas(s['respuestas']);
    final alertas = aInt(s['alertas']);
    final conFoto = resp.where((r) => txt(r, 'foto').isNotEmpty).toList();
    final sinFoto = resp.where((r) => txt(r, 'foto').isEmpty).toList();
    final vehiculo = txt(s, 'vehiculo');
    final placa = txt(s, 'placa');
    void ver(int i) => verImagenes(
          context,
          [for (final r in conFoto) NetworkImage(urlDelSitio(txt(r, 'foto')))],
          inicial: i,
          titulo: 'Check-in diario',
          titulos: [for (final r in conFoto) '${txt(r, 'p')}: ${textoDe(r)}'],
        );
    return CajaFicha(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CabeceraFicha(
            icono: '🚐',
            titulo: 'Check-in diario',
            color: _azul,
            sello: alertas > 0 ? Sello('⚠️ $alertas por revisar', tonoRojo) : Sello('✅ Todo bien', tonoVerde),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 4),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                Text(vehiculo.isEmpty ? 'Vehículo' : vehiculo, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, height: 1.2, letterSpacing: -0.2, color: pal.tinta)),
                if (placa.isNotEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: pal.claro(const Color(0xFFEFF6FF)),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: pal.claro(const Color(0xFFBFDBFE))),
                    ),
                    child: Text(placa,
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.7, color: pal.oscuro(_azul), fontFeatures: const [FontFeature.tabularFigures()])),
                  ),
              ],
            ),
          ),
          if (conFoto.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 4),
              child: LayoutBuilder(builder: (context, caja) {
                final ancho = caja.maxWidth;
                final celda = (ancho - 6) / 2;
                final n = conFoto.length;
                return Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (var i = 0; i < n; i++)
                      // Sola, o la última de unas impares: a lo ancho (16:10); las demás, cuadradas.
                      n == 1 || (n.isOdd && i == n - 1)
                          ? SizedBox(width: ancho, height: ancho * 10 / 16, child: _Foto(r: conFoto[i], i: i, alTocar: () => ver(i)))
                          : SizedBox(width: celda, height: celda, child: _Foto(r: conFoto[i], i: i, alTocar: () => ver(i))),
                  ],
                );
              }),
            ),
          if (sinFoto.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Column(
                children: [
                  for (var i = 0; i < sinFoto.length; i++)
                    Container(
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      decoration: BoxDecoration(border: i == 0 ? null : Border(top: BorderSide(color: pal.rayaSuave))),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: Text(txt(sinFoto[i], 'p'), style: TextStyle(fontSize: 12.5, color: pal.oscuro(const Color(0xFF475569))))),
                          const SizedBox(width: 10),
                          Flexible(
                            child: Text(
                              '${aBool(sinFoto[i]['mal']) ? '⚠️ ' : ''}${textoDe(sinFoto[i])}',
                              textAlign: TextAlign.right,
                              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: aBool(sinFoto[i]['mal']) ? pal.oscuro(const Color(0xFFB91C1C)) : pal.tinta),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          _Descripcion(s: s, respuestas: resp, fotos: conFoto.length),
        ],
      ),
    );
  }
}

/// La descripción de abajo (`checkinDiarioDescripcion` de la web, 31 oct 2026, Marcos: «haz una mejor descripción
/// abajo»): qué hay que revisar —o que todo salió bien—, la observación con su título, y quién lo revisó, cuándo, cuántas
/// respuestas y cuántas fotos.
class _Descripcion extends StatelessWidget {
  const _Descripcion({required this.s, required this.respuestas, required this.fotos});

  final Map<String, dynamic> s;
  final List<Map<String, dynamic>> respuestas;
  final int fotos;

  static const _dias = ['domingo', 'lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado'];
  static const _meses = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];

  /// «JESUS RUIZ» → «Jesus Ruiz».
  static String nombreDe(String n) => n.toLowerCase().replaceAllMapped(RegExp(r'(^|\s)(\S)'), (m) => '${m[1]}${m[2]!.toUpperCase()}');

  /// «sábado 31 oct, 9:44 am»: de `fecha` (Y-m-d) y `hora`.
  static String cuandoDe(String fecha, String hora) {
    var t = '';
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(fecha);
    if (m != null) {
      final d = DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
      t = '${_dias[d.weekday % 7]} ${d.day} ${_meses[d.month - 1]}';
    }
    if (hora.isNotEmpty) t += '${t.isEmpty ? '' : ', '}$hora';
    return t;
  }

  @override
  Widget build(BuildContext context) {
    final malas = respuestas.where((r) => aBool(r['mal'])).toList();
    final bien = respuestas.length - malas.length;
    final nombre = nombreDe(txt(s, 'por'));
    final cuando = cuandoDe(txt(s, 'fecha'), txt(s, 'hora'));
    final observacion = txt(s, 'observacion');
    final rojo = pal.oscuro(const Color(0xFFB91C1C));
    final gris = pal.oscuro(const Color(0xFF64748B));
    final n = respuestas.length;
    Widget dato(String etiqueta, Widget valor) => Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(width: 84, child: Text(etiqueta, style: TextStyle(fontSize: 12, height: 1.35, fontWeight: FontWeight.w600, color: gris))),
              const SizedBox(width: 10),
              Expanded(child: valor),
            ],
          ),
        );
    final fuerte = TextStyle(fontSize: 12, height: 1.35, fontWeight: FontWeight.w700, color: pal.tinta);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // El estado: lo que hay que revisar, en rojo, o «Todo en orden», en verde.
        Container(
          margin: const EdgeInsets.only(top: 10),
          padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
          decoration: BoxDecoration(
            color: pal.claro(malas.isEmpty ? const Color(0xFFF0FDF4) : const Color(0xFFFEF2F2)),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: pal.claro(malas.isEmpty ? const Color(0xFFBBF7D0) : const Color(0xFFFECACA))),
          ),
          child: malas.isEmpty
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('✅ Todo en orden', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFF166534)))),
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text('Las $n revisiones salieron bien.', style: TextStyle(fontSize: 12, color: pal.oscuro(const Color(0xFF166534)))),
                    ),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(malas.length == 1 ? '⚠️ Hay 1 cosa por revisar' : '⚠️ Hay ${malas.length} cosas por revisar',
                        style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFF991B1B)))),
                    const SizedBox(height: 6),
                    for (final r in malas)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: Text(txt(r, 'p'), style: TextStyle(fontSize: 12, color: pal.oscuro(const Color(0xFF7F1D1D))))),
                            const SizedBox(width: 10),
                            Flexible(
                              child: Text(TarjetaCheckinDiario.textoDe(r), textAlign: TextAlign.right, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: rojo)),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
        // La observación, con su título.
        if (observacion.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.fromLTRB(11, 8, 11, 8),
            decoration: BoxDecoration(
              color: pal.claro(const Color(0xFFF8FAFC)),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: pal.claro(const Color(0xFFE2E8F0))),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('📝 OBSERVACIÓN', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.45, color: pal.oscuro(const Color(0xFF475569)))),
                Padding(padding: const EdgeInsets.only(top: 3), child: Text(observacion, style: TextStyle(fontSize: 13, height: 1.4, color: pal.tinta))),
              ],
            ),
          ),
        // Quién, cuándo, cuánto se revisó y las fotos.
        Container(
          margin: const EdgeInsets.only(top: 10),
          padding: const EdgeInsets.only(top: 4),
          decoration: BoxDecoration(border: Border(top: BorderSide(color: pal.rayaSuave))),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (nombre.isNotEmpty) dato('Revisado por', Text(nombre, style: fuerte)),
              if (cuando.isNotEmpty) dato('Fecha', Text(cuando, style: fuerte)),
              dato(
                'Revisión',
                Text.rich(
                  TextSpan(children: [
                    TextSpan(text: '$n ${n == 1 ? 'respuesta' : 'respuestas'} · $bien bien'),
                    if (malas.isNotEmpty) TextSpan(text: ' · ${malas.length} por revisar', style: TextStyle(color: rojo)),
                  ]),
                  style: fuerte,
                ),
              ),
              if (fotos > 0) dato('Fotos', Text('$fotos ${fotos == 1 ? 'foto' : 'fotos'} · toca una para verla en grande', style: fuerte)),
            ],
          ),
        ),
      ],
    );
  }
}

/// Una foto de la cuadrícula, con la pregunta y la respuesta encima; si `mal`, el aro rojo y «⚠️ Revisar».
class _Foto extends StatelessWidget {
  const _Foto({required this.r, required this.i, required this.alTocar});

  final Map<String, dynamic> r;
  final int i;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final mal = aBool(r['mal']);
    return Semantics(
      button: true,
      label: '${txt(r, 'p')}: ${TarjetaCheckinDiario.textoDe(r)}. Ver la foto',
      child: GestureDetector(
        key: ValueKey('checkin_foto_$i'),
        onTap: alTocar,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Container(
            foregroundDecoration: mal ? BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: const Color(0xFFEF4444), width: 3)) : null,
            color: pal.claro(const Color(0xFFE2E8F0)),
            child: Stack(
              fit: StackFit.expand,
              children: [
                FotoDeRed(urlDelSitio(txt(r, 'foto'))),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(8, 22, 8, 7),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0xD10F172A), Color(0x000F172A)]),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(txt(r, 'p'), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, height: 1.25, color: Color(0xD9FFFFFF))),
                        Text(TarjetaCheckinDiario.textoDe(r),
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, height: 1.25, color: mal ? const Color(0xFFFECACA) : Colors.white)),
                      ],
                    ),
                  ),
                ),
                if (mal)
                  Positioned(
                    top: 6,
                    left: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(color: const Color(0xFFDC2626), borderRadius: BorderRadius.circular(999)),
                      child: const Text('⚠️ Revisar', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Colors.white)),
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
