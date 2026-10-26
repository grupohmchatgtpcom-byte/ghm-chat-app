import 'package:chat_ghm/api/almacenamiento.dart';
import 'package:chat_ghm/pantallas/ajustes_chats.dart';
import 'package:chat_ghm/pantallas/almacenamiento_pantalla.dart';
import 'package:chat_ghm/ui/apariencia.dart';
import 'package:chat_ghm/ui/burbuja.dart';
import 'package:chat_ghm/ui/cambio_de_tema.dart';
import 'package:chat_ghm/ui/tema.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Perfil y ajustes como Telegram (26 oct 2026): el modo diurno/nocturno y los temas de las pantallas del chat, el
/// tamaño del texto y las esquinas de las burbujas, y «Datos y almacenamiento».
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => Apariencia.instancia.reiniciar());

  test('de día, con el tema clásico, la paleta es la de siempre', () {
    final p = Paleta.de(temasChat.first, false);
    expect(p.nocturno, isFalse);
    expect(p.tinta, tinta);
    expect(p.gris, gris);
    expect(p.tgAzul, tgAzul);
    expect(p.tgBurbujaMia, tgBurbujaMia);
    expect(p.tgFondo, tgFondo);
    expect(p.fondo, Colors.white);
    expect(p.texto, const Color(0xFF000000));
  });

  test('de noche, fondo oscuro y texto claro; cada tema trae su acento', () {
    final p = Paleta.de(temasChat.first, true);
    expect(p.nocturno, isTrue);
    expect(p.fondo.computeLuminance(), lessThan(0.05));
    expect(p.tinta.computeLuminance(), greaterThan(0.8));
    expect(p.texto.computeLuminance(), greaterThan(0.8));
    expect(temasChat.length, greaterThanOrEqualTo(5));
    expect({for (final t in temasChat) t.acento}.length, temasChat.length, reason: 'los temas no repiten acento');
    final oceano = Paleta.de(temasChat[1], false);
    expect(oceano.tgAzul, temasChat[1].acento);
    expect(oceano.tgBurbujaMia, temasChat[1].burbujaMia);
  });

  test('alternar pasa de diurno a nocturno y al revés; el automático sigue al teléfono', () {
    final a = Apariencia.instancia;
    expect(a.nocturno, isFalse);
    a.alternar();
    expect(a.nocturno, isTrue);
    expect(pal.nocturno, isTrue, reason: 'la paleta se rehace');
    a.alternar();
    expect(a.nocturno, isFalse);
    a.ponerModo('sistema');
    expect(a.automatico, isTrue);
  });

  test('el texto y las esquinas se quedan dentro de sus límites, y el tema elegido manda', () {
    final a = Apariencia.instancia;
    a.ponerTamanoTexto(40);
    expect(a.tamanoTexto, Apariencia.tamanoMaximo);
    a.ponerTamanoTexto(3);
    expect(a.tamanoTexto, Apariencia.tamanoMinimo);
    a.ponerEsquinas(0);
    expect(a.esquinas, Apariencia.esquinasMinimas);
    a.ponerTema(2);
    expect(pal.tgAzul, temasChat[2].acento);
    a.ponerTema(99);
    expect(a.tema, 2, reason: 'un tema que no existe no se elige');
  });

  test('la burbuja toma las esquinas de los ajustes', () {
    const caja = Rect.fromLTWH(0, 0, 200, 60);
    final normal = const FormaBurbuja(mia: false).getOuterPath(caja);
    final cuadrada = const FormaBurbuja(mia: false, esquinas: 4).getOuterPath(caja);
    // La esquina de arriba a la derecha (la del otro lado, siempre la grande): con esquinas casi rectas el punto
    // (198, 2) queda dentro; con las de 17, fuera.
    expect(cuadrada.contains(const Offset(198, 2)), isTrue);
    expect(normal.contains(const Offset(198, 2)), isFalse);
  });

  test('la caché se cuenta por tipo de archivo y se dice en KB/MB', () {
    expect(Almacenamiento.categoriaDe('12.jpg'), 'fotos');
    expect(Almacenamiento.categoriaDe('12_mini.jpg'), 'fotos');
    expect(Almacenamiento.categoriaDe('3.mp4'), 'videos');
    expect(Almacenamiento.categoriaDe('4.m4a'), 'voz');
    expect(Almacenamiento.categoriaDe('5.pdf'), 'documentos');
    expect(Almacenamiento.legible(0), '0 B');
    expect(Almacenamiento.legible(1536), '1,5 KB');
    expect(Almacenamiento.legible(5 * 1024 * 1024), '5,0 MB');
    expect(Almacenamiento.plazos.keys, containsAll([3, 7, 30, 0]));
  });

  testWidgets('Ajustes de chats: vista previa, temas y el modo nocturno', (t) async {
    final semantica = t.ensureSemantics();
    await t.pumpWidget(const MaterialApp(home: AjustesChatsPantalla()));
    await t.pump();
    expect(find.text('Tamaño del texto del mensaje'), findsOneWidget);
    expect(find.text('Es de mañana en Tokio 😎'), findsOneWidget);
    // La etiqueta se junta con el texto de la tarjeta: se busca por cómo empieza.
    final oceano = find.bySemanticsLabel(RegExp('^Tema ${RegExp.escape(temasChat[1].nombre)}'));
    expect(oceano, findsOneWidget);

    await t.tap(oceano);
    await t.pump();
    expect(Apariencia.instancia.tema, 1);

    expect(find.text('Cambiar al modo nocturno'), findsOneWidget);
    await alternarModoNocturno();
    await t.pump();
    expect(Apariencia.instancia.nocturno, isTrue);
    expect(find.text('Cambiar al modo diurno'), findsOneWidget);
    semantica.dispose();
  });

  testWidgets('con la letra más grande, la vista previa crece y no se desborda', (t) async {
    Apariencia.instancia.ponerTamanoTexto(Apariencia.tamanoMaximo);
    await t.pumpWidget(const MaterialApp(home: AjustesChatsPantalla()));
    await t.pump();
    expect(t.takeException(), isNull);
    expect(find.text('Es de mañana en Tokio 😎'), findsOneWidget);
  });

  testWidgets('Datos y almacenamiento enseña la caché y el plazo para conservar', (t) async {
    await t.pumpWidget(const MaterialApp(home: AlmacenamientoPantalla()));
    await t.pump();
    await t.pump();
    expect(find.text('Uso del almacenamiento'), findsOneWidget);
    expect(find.text('Conservar multimedia'), findsOneWidget);
    for (final p in Almacenamiento.plazos.values) {
      expect(find.text(p), findsOneWidget);
    }
  });
}
