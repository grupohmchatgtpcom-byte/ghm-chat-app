import 'dart:io';

import 'package:chat_ghm/api/fotos.dart';
import 'package:chat_ghm/modelos/fichas.dart';
import 'package:chat_ghm/ui/apariencia.dart';
import 'package:chat_ghm/ui/ficha_comun.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// El modo nocturno en TODA la app, como Telegram (27 oct 2026): de noche ninguna pantalla queda blanca, cada tema tiñe
/// su noche, y de día nada cambia. Y la foto de perfil guardada tiene que ser una foto.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => Apariencia.instancia.reiniciar());
  tearDown(() => Apariencia.instancia.reiniciar());

  double luz(Color c) => HSLColor.fromColor(c).lightness;

  test('de día, los colores fijos de las pantallas son los de siempre', () {
    for (final c in const [Colors.white, Color(0xFFFEF3C7), Color(0xFFB91C1C), Color(0xFF0F172A), Color(0x33FFFFFF)]) {
      expect(pal.claro(c), c);
      expect(pal.oscuro(c), c);
      expect(pal.pantalla(c), c);
    }
    expect(pal.tarjeta, Colors.white);
    expect(tonoAmbar.fondo, const Color(0xFFFEF3C7), reason: 'los sellos de las fichas, como en la web');
    expect(tonoAmbar.letra, const Color(0xFFB45309));
  });

  test('de noche, los fondos claros pasan a las capas oscuras y los textos oscuros se aclaran', () {
    Apariencia.instancia.ponerModo('nocturno');
    expect(pal.claro(Colors.white), pal.tarjeta);
    expect(pal.claro(const Color(0xFFF8FAFC)), pal.superficie);
    expect(pal.pantalla(const Color(0xFFF8FAFC)), pal.fondoAgrupado, reason: 'el fondo de la pantalla va debajo de las tarjetas');

    final ambar = pal.claro(const Color(0xFFFEF3C7));
    expect(luz(ambar), lessThan(0.3));
    expect(HSLColor.fromColor(ambar).hue, closeTo(HSLColor.fromColor(const Color(0xFFFEF3C7)).hue, 3), reason: 'el mismo tono, oscuro');

    expect(pal.oscuro(const Color(0xFF0F172A)), pal.tinta);
    // La regla de la auditoría (27 oct 2026): un texto de noche llega a 4,5:1, con su mismo tono.
    for (final c in const [Color(0xFFB91C1C), Color(0xFF1D4ED8), Color(0xFF6D28D9), Color(0xFF15803D), Color(0xFF0F766E)]) {
      final n = pal.oscuro(c);
      expect(Paleta.contraste(n, pal.superficie), greaterThanOrEqualTo(4.5), reason: '$c se lee');
      expect(HSLColor.fromColor(n).hue, closeTo(HSLColor.fromColor(c).hue, 4), reason: '$c conserva su tono');
    }
    // Uno que ya se lee no se toca.
    expect(pal.oscuro(const Color(0xFFCBD5E1)), const Color(0xFFCBD5E1));
    // Y uno casi legible se aclara un poco, no se cambia por otro.
    expect(Paleta.contraste(pal.oscuro(const Color(0xFF94A3B8)), pal.superficie), greaterThanOrEqualTo(4.5));

    // Un acento o un velo no se tocan.
    expect(pal.claro(const Color(0xFF16A34A)), const Color(0xFF16A34A));
    expect(pal.claro(const Color(0x33FFFFFF)), const Color(0x33FFFFFF));
    expect(pal.oscuro(Colors.white), Colors.white);

    expect(luz(tonoVerde.fondo), lessThan(0.3), reason: 'los sellos de las fichas también');
    expect(Paleta.contraste(tonoVerde.letra, tonoVerde.fondo), greaterThanOrEqualTo(4.5));
  });

  test('la auditoría de contraste: de noche, todo texto a 4,5:1 en los seis temas', () {
    for (final t in temasChat) {
      final p = Paleta.de(t, true);
      final textos = {
        'tinta': p.tinta, 'tinta2': p.tinta2, 'gris': p.gris, 'gris2': p.gris2, 'hora': p.tgHora, 'vista previa': p.tgMensaje,
        'acento como texto': p.tgAzulTexto, 'enlace': p.azulFuerte, 'banda de no leídos': p.tgTextoBandaNoLeidos,
      };
      final fondos = {'fondo': p.fondo, 'tarjeta': p.tarjeta, 'superficie': p.superficie, 'agrupado': p.fondoAgrupado};
      for (final x in textos.entries) {
        for (final f in fondos.entries) {
          expect(Paleta.contraste(x.value, f.value), greaterThanOrEqualTo(4.5), reason: '${t.nombre}: ${x.key} sobre ${f.key}');
        }
      }
      expect(Paleta.contraste(p.texto, p.tgBurbujaMia), greaterThanOrEqualTo(4.5), reason: '${t.nombre}: el texto de tu burbuja');
      expect(Paleta.contraste(p.texto, p.tgBurbujaOtro), greaterThanOrEqualTo(4.5), reason: '${t.nombre}: el texto de la ajena');
    }
  });

  test('como Telegram: cada tema tiñe su noche y el acento va en los botones', () {
    final clasico = Paleta.de(temasChat[0], true);
    expect(clasico.fondoAgrupado, const Color(0xFF0E1621), reason: 'el azul pizarra de siempre');
    final lavanda = Paleta.de(temasChat[3], true);
    expect(lavanda.fondo, isNot(clasico.fondo));
    expect(lavanda.fondo.computeLuminance(), lessThan(0.02), reason: 'casi negro');
    expect(HSLColor.fromColor(lavanda.tarjeta).hue, closeTo(HSLColor.fromColor(temasChat[3].acento).hue, 30), reason: 'con un toque de su color');
    expect(lavanda.tgBurbujaMia.computeLuminance(), greaterThan(lavanda.tarjeta.computeLuminance() * 2), reason: 'la burbuja propia, viva');
    expect(lavanda.seleccion, isNot(clasico.seleccion), reason: 'lo elegido, del color del tema');

    Apariencia.instancia.ponerModo('nocturno');
    Apariencia.instancia.ponerTema(3);
    final tema = Apariencia.instancia.temaMaterial;
    expect(tema.brightness, Brightness.dark);
    expect(tema.colorScheme.primary, pal.azulPrimario);
    expect(tema.filledButtonTheme.style?.backgroundColor?.resolve({}), pal.azulPrimario);
    expect(tema.scaffoldBackgroundColor, pal.fondo);
  });

  testWidgets('la caja de una ficha del chat es oscura de noche', (t) async {
    Apariencia.instancia.ponerModo('nocturno');
    await t.pumpWidget(MaterialApp(home: Scaffold(body: CajaFicha(child: Text('Cobro #1')))));
    final caja = t.widget<Container>(find.ancestor(of: find.text('Cobro #1'), matching: find.byType(Container)).first);
    final color = (caja.decoration! as BoxDecoration).color!;
    expect(color, pal.tarjeta);
    expect(color.computeLuminance(), lessThan(0.05));
  });

  test('una foto guardada tiene que ser una foto (no la página del anti-bots)', () async {
    final d = Directory.systemTemp.createTempSync('fotos');
    final jpg = File('${d.path}/a.jpg')..writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xE0, 0, 16, 74, 70, 73, 70, 0, 1]);
    final png = File('${d.path}/b.png')..writeAsBytesSync([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
    final html = File('${d.path}/c.jpg')..writeAsStringSync('<!DOCTYPE html><html>verificando tu navegador</html>');
    final vacio = File('${d.path}/d.jpg')..writeAsBytesSync([]);
    expect(await CacheFotos.esImagen(jpg), isTrue);
    expect(await CacheFotos.esImagen(png), isTrue);
    expect(await CacheFotos.esImagen(html), isFalse);
    expect(await CacheFotos.esImagen(vacio), isFalse);
    expect(await CacheFotos.esImagen(File('${d.path}/no_existe.jpg')), isFalse);
    d.deleteSync(recursive: true);
  });
}
