import 'package:flutter/material.dart';

import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../pantallas/checkin_llaves_panel.dart';
import '../pantallas/visor_imagenes.dart';
import 'apariencia.dart';
import 'checkin_llaves_comun.dart';
import 'ficha_checkin_equipo.dart' show DatosDeFicha, FotoDeCheckin, RecuadroFicha;
import 'ficha_comun.dart';
import 'ficha_tarjetas.dart' show ContextoFicha;

// Las fichas de «Checkin de llaves» en el chat (app 0.9.35, 11 nov 2026): `checkin_llave` (un checkin, una por paso de su
// proceso) y `llaves_juego` (un juego registrado, editado o desincorporado). Se pintan del snapshot, la foto de ese momento;
// las fotos son rutas relativas al sitio.

const _marron = Color(0xFF92400E);

/// Un sello del color de un resultado.
Tono _tonoDe(Color c) => Tono(Color.lerp(Colors.white, c, 0.12)!, c, Color.lerp(Colors.white, c, 0.35)!);

/// Lo que dice el recuadro del paso de un checkin, o null en una ficha sin paso.
({Tono tono, String titulo, String texto})? pasoDeCheckinLlaves(Map<String, dynamic> s) {
  final q = txt(s, 'quien');
  return switch (txt(s, 'evento')) {
    'por_confirmar' => (tono: tonoAmbar, titulo: '⏳ Falta la confirmación de Dirección', texto: ''),
    'por_verificar' => (tono: tonoAmbar, titulo: '⏳ Falta la verificación de presidencia', texto: q.isEmpty ? '' : 'Confirmado por $q'),
    'terminada' => (tono: tonoVerde, titulo: '✅ Terminado', texto: q.isEmpty ? '' : 'Verificado por $q'),
    _ => null,
  };
}

/// «3 puertas · 2 bien · 1 regular»: lo que es cero no se dice.
String resumenDePuertas(Map<String, dynamic> s) {
  final n = aInt(s['puertas']);
  return [
    '$n ${n == 1 ? 'puerta' : 'puertas'}',
    if (aInt(s['bien']) > 0) '${aInt(s['bien'])} bien',
    if (aInt(s['regular']) > 0) '${aInt(s['regular'])} regular',
    if (aInt(s['mal']) > 0) '${aInt(s['mal'])} mal',
  ].join(' · ');
}

/// El checkin de un juego de llaves en el chat. La primera ficha (`por_confirmar`) lleva las fotos y lo que falla; las de
/// los pasos siguientes son cortas, porque el checkin ya está arriba.
class TarjetaCheckinLlave extends StatelessWidget {
  const TarjetaCheckinLlave({super.key, required this.ficha, required this.c, required this.comentar});

  final FichaAccion ficha;
  final ContextoFicha c;
  final Widget comentar;

  @override
  Widget build(BuildContext context) {
    final s = ficha.snapshot;
    final evento = txt(s, 'evento');
    final corta = const {'por_verificar', 'terminada'}.contains(evento);
    final paso = pasoDeCheckinLlaves(s);
    final fotos = corta ? const <Map<String, dynamic>>[] : aListaDeMapas(s['fotos']);
    final fallas = corta ? const <Map<String, dynamic>>[] : aListaDeMapas(s['fallas']);
    final totalFotos = aInt(s['fotos_total']) > 0 ? aInt(s['fotos_total']) : aListaDeMapas(s['fotos']).length;
    final color = colorDeLlaves(s);
    final id = aInt(s['checkin_id']) > 0 ? aInt(s['checkin_id']) : ficha.entidadId;
    final observacion = txt(s, 'observacion');
    final direccion = txt(s, 'direccion');
    final cuando = '${txt(s, 'fecha')}${txt(s, 'hora').isEmpty ? '' : ', ${txt(s, 'hora')}'}';
    final todoBien = aInt(s['puertas']) > 0 && aInt(s['regular']) == 0 && aInt(s['mal']) == 0;
    void ver(int i) => verImagenes(
          context,
          [for (final f in fotos) NetworkImage(urlDelSitio(txt(f, 'foto')))],
          inicial: i,
          titulo: 'Checkin de llaves',
          titulos: [for (final f in fotos) txt(f, 'p')],
        );
    return CajaFicha(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CabeceraFicha(
            icono: '🔑',
            titulo: 'Checkin de llaves',
            color: _marron,
            sello: txt(s, 'resultado_texto').isEmpty ? null : Sello(txt(s, 'resultado_texto'), _tonoDe(color)),
          ),
          Text(txt(s, 'ubicacion').isEmpty ? 'Juego de llaves' : txt(s, 'ubicacion'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, height: 1.2, letterSpacing: -0.2, color: pal.tinta)),
          if (direccion.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(direccion, style: TextStyle(fontSize: 12.5, color: pal.oscuro(const Color(0xFF475569))))),
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 6),
            child: Text(resumenDePuertas(s), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.oscuro(const Color(0xFF334155)))),
          ),
          if (fotos.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2, bottom: 2),
              child: LayoutBuilder(builder: (context, caja) {
                final ancho = caja.maxWidth;
                final celda = (ancho - 6) / 2;
                final n = fotos.length;
                return Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (var i = 0; i < n; i++)
                      // Sola, o la última de unas impares: a lo ancho (16:10); las demás, cuadradas.
                      n == 1 || (n.isOdd && i == n - 1)
                          ? SizedBox(width: ancho, height: ancho * 10 / 16, child: FotoDeCheckin(f: fotos[i], i: i, alTocar: () => ver(i)))
                          : SizedBox(width: celda, height: celda, child: FotoDeCheckin(f: fotos[i], i: i, alTocar: () => ver(i))),
                  ],
                );
              }),
            ),
          if (paso != null) RecuadroFicha(tono: paso.tono, titulo: paso.titulo, texto: paso.texto),
          if (!corta && fallas.isNotEmpty) _Fallas(fallas: fallas),
          if (!corta && fallas.isEmpty && todoBien)
            RecuadroFicha(tono: tonoVerde, titulo: '✅ Todas las puertas bien', texto: 'Ninguna salió regular ni mala.'),
          if (!corta && observacion.isNotEmpty)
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
          DatosDeFicha([
            if (txt(s, 'codigo').isNotEmpty) ('Código', txt(s, 'codigo')),
            if (txt(s, 'juego_codigo').isNotEmpty) ('Juego', txt(s, 'juego_codigo')),
            if (txt(s, 'por').isNotEmpty) ('Revisó', txt(s, 'por')),
            if (txt(s, 'fecha').isNotEmpty) ('Fecha', cuando),
            if (totalFotos > 0) ('Fotos', '$totalFotos ${totalFotos == 1 ? 'foto' : 'fotos'}'),
          ]),
          BotonFicha(
            key: const ValueKey('ficha_ver_checkin_llaves'),
            texto: 'Ver el checkin',
            claro: true,
            alTocar: id <= 0 ? null : () => Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => CheckinLlavesPantalla(api: c.api, id: id))),
          ),
          comentar,
        ],
      ),
    );
  }
}

/// Las puertas que no salieron bien: «⚠️ Reja · Regular — Cuesta abrir». En rojo si alguna está mala; si no, en ámbar.
class _Fallas extends StatelessWidget {
  const _Fallas({required this.fallas});

  final List<Map<String, dynamic>> fallas;

  @override
  Widget build(BuildContext context) {
    final mala = fallas.any((f) => txt(f, 'estado') == 'malo');
    final fondo = mala ? const Color(0xFFFEF2F2) : const Color(0xFFFFFBEB);
    final borde = mala ? const Color(0xFFFECACA) : const Color(0xFFFDE68A);
    final tinta = mala ? const Color(0xFF991B1B) : _marron;
    final n = fallas.length;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
      decoration: BoxDecoration(color: pal.claro(fondo), borderRadius: BorderRadius.circular(10), border: Border.all(color: pal.claro(borde))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(n == 1 ? '1 puerta por revisar' : '$n puertas por revisar', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: pal.oscuro(tinta))),
          const SizedBox(height: 5),
          for (final f in fallas)
            Padding(
              padding: const EdgeInsets.only(bottom: 3),
              child: Text(
                '⚠️ ${txt(f, 'puerta')} · ${txt(f, 'estado_texto')}${txt(f, 'obs').isEmpty ? '' : ' — ${txt(f, 'obs')}'}',
                style: TextStyle(fontSize: 12.5, height: 1.35, color: pal.oscuro(txt(f, 'estado') == 'malo' ? const Color(0xFFB91C1C) : const Color(0xFF92400E))),
              ),
            ),
        ],
      ),
    );
  }
}

/// Un juego de llaves en el chat: registrado, editado (con lo que cambió) o desincorporado. Su número es el del juego, no
/// el de un checkin.
class TarjetaJuegoLlaves extends StatelessWidget {
  const TarjetaJuegoLlaves({super.key, required this.ficha, required this.c, required this.comentar});

  final FichaAccion ficha;
  final ContextoFicha c;
  final Widget comentar;

  @override
  Widget build(BuildContext context) {
    final s = ficha.snapshot;
    final (sello, tono) = switch (txt(s, 'evento')) {
      'juego_nuevo' => ('Registrado', tonoVerde),
      'juego_editado' => ('Editado', tonoAzul),
      'juego_desincorporado' => ('Desincorporado', tonoGris),
      _ => ('', tonoGris),
    };
    final id = ficha.entidadId > 0 ? ficha.entidadId : aInt(s['juego_id']);
    final cambios = s['cambios'] is List ? [for (final x in s['cambios'] as List) aTexto(x)].where((x) => x.trim().isNotEmpty).toList() : const <String>[];
    final nombres = s['nombres_puertas'] is List ? [for (final x in s['nombres_puertas'] as List) aTexto(x)].where((x) => x.trim().isNotEmpty).toList() : const <String>[];
    final foto = txt(s, 'foto');
    final direccion = txt(s, 'direccion');
    final por = txt(s, 'por').isNotEmpty ? txt(s, 'por') : txt(s, 'quien');
    final cuando = '${txt(s, 'fecha')}${txt(s, 'hora').isEmpty ? '' : ', ${txt(s, 'hora')}'}';
    return CajaFicha(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CabeceraFicha(icono: '🔑', titulo: 'Juego de llaves', color: _marron, sello: sello.isEmpty ? null : Sello(sello, tono)),
          Text(txt(s, 'ubicacion').isEmpty ? 'Juego de llaves' : txt(s, 'ubicacion'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, height: 1.2, letterSpacing: -0.2, color: pal.tinta)),
          if (direccion.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(direccion, style: TextStyle(fontSize: 12.5, color: pal.oscuro(const Color(0xFF475569))))),
          if (foto.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Semantics(
                button: true,
                label: 'Ver la foto del juego',
                child: GestureDetector(
                  onTap: () => verImagenes(context, [NetworkImage(urlDelSitio(foto))], titulo: txt(s, 'ubicacion')),
                  child: ClipRRect(borderRadius: BorderRadius.circular(10), child: AspectRatio(aspectRatio: 16 / 10, child: FotoDeRed(urlDelSitio(foto)))),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('🔑 ${llavesYPuertas(s)}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.oscuro(const Color(0xFF334155)))),
          ),
          if (nombres.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [for (final n in nombres) Pastilla('🚪 $n', fondo: const Color(0xFFFEF3C7), letra: _marron)],
              ),
            ),
          if (cambios.isNotEmpty) RecuadroFicha(tono: tonoGris, titulo: 'Lo que cambió', texto: cambios.join('\n')),
          DatosDeFicha([
            if (txt(s, 'codigo').isNotEmpty) ('Código', txt(s, 'codigo')),
            if (por.isNotEmpty) ('Por', por),
            if (txt(s, 'fecha').isNotEmpty) ('Fecha', cuando),
          ]),
          BotonFicha(
            key: const ValueKey('ficha_ver_juego_llaves'),
            texto: 'Ver el juego',
            claro: true,
            alTocar: id <= 0 ? null : () => Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => JuegoLlavesPantalla(api: c.api, id: id))),
          ),
          comentar,
        ],
      ),
    );
  }
}
