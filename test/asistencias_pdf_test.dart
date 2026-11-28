import 'dart:convert';
import 'dart:io';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/pantallas/asistencias.dart';
import 'package:chat_ghm/pantallas/asistencias_ranking.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'apoyo.dart';

// El PDF de Asistencias (el del día y el del ranking) con «Enviar por WhatsApp» o «Descargar» (20 nov 2026, pedido de
// Jesús; la web en a7bc98e5). El PDF se pide al abrir la hoja. «Enviar por WhatsApp» va a la hoja de compartir con el
// archivo y su texto; «Descargar», al «Guardar como» con su nombre. Aquí no hay plugins: los dos se cambian por
// `compartirPdfDePrueba` y `guardarPdfDePrueba`, y la carpeta temporal (path_provider) es una de verdad.

final _pdf = Uint8List.fromList(utf8.encode('%PDF-1.4 asistencia'));

void main() {
  group('El texto que acompaña al PDF', () {
    test('el del día lleva el día de la semana y el mes', () {
      expect(textoPdfDelDia('2026-10-22'), 'Asistencia del jueves 22 de octubre');
      expect(textoPdfDelDia('2026-11-20'), 'Asistencia del viernes 20 de noviembre');
      expect(textoPdfDelDia(''), 'Asistencia del día');
    });

    test('el del ranking dice la vista y el período', () {
      expect(textoPdfRanking('asistencia', 'Octubre 2026'), 'Ranking de asistencia · Octubre 2026');
      expect(textoPdfRanking('extras', 'Semana del 16 al 21 de noviembre'), 'Horas extras · Semana del 16 al 21 de noviembre');
      expect(textoPdfRanking('asistencia', ''), 'Ranking de asistencia');
    });

    test('el de una persona arma URL, archivo y texto para día, semana y mes', () {
      expect(slugArchivoPdf('Ana María Pérez'), 'ana-maria-perez');
      expect(urlPdfRankingPersona(42, 'dia', '2026-11-28'), endsWith('/mi-panel/asistencias/ranking/persona/42/pdf?periodo=dia&fecha=2026-11-28'));
      expect(urlPdfRankingPersona(42, 'semana', '2026-11-23'), endsWith('/mi-panel/asistencias/ranking/persona/42/pdf?periodo=semana&fecha=2026-11-23'));
      expect(urlPdfRankingPersona(42, 'mes', '2026-11-01'), endsWith('/mi-panel/asistencias/ranking/persona/42/pdf?periodo=mes&fecha=2026-11-01'));
      expect(archivoPdfRankingPersona('Ana María Pérez', 'mes', '2026-11-01'), 'Asistencia-ana-maria-perez-mes-2026-11-01.pdf');
      expect(textoPdfRankingPersona('Ana María Pérez', 'Noviembre 2026'), 'Asistencia de Ana María Pérez · Noviembre 2026');
    });
  });

  group('La hoja del PDF', () {
    late Directory tmp;
    late List<http.BaseRequest> pedidos;
    File? compartido;
    String? textoCompartido;
    String? guardadoComo;
    Uint8List? bytesGuardados;

    setUp(() {
      pedidos = [];
      compartido = null;
      textoCompartido = null;
      guardadoComo = null;
      bytesGuardados = null;
      compartirPdfDePrueba = (f, t) async {
        compartido = f;
        textoCompartido = t;
      };
      guardarPdfDePrueba = (nombre, bytes) async {
        guardadoComo = nombre;
        bytesGuardados = bytes;
        return '/storage/emulated/0/Download/$nombre';
      };
    });

    tearDown(() {
      compartirPdfDePrueba = null;
      guardarPdfDePrueba = null;
    });

    Future<void> abrir(WidgetTester tester, {http.Response? respuesta}) async {
      tmp = Directory.systemTemp.createTempSync('asistencias_pdf_');
      addTearDown(() {
        try {
          tmp.deleteSync(recursive: true);
        } on FileSystemException {
          // Windows no deja borrar un archivo que todavía se está escribiendo: la carpeta temporal la limpia el sistema.
        }
      });
      const canal = MethodChannel('plugins.flutter.io/path_provider');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(canal, (_) async => tmp.path);
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(canal, null));
      final api = Api(cliente: MockClient((r) async {
        pedidos.add(r);
        return respuesta ?? http.Response.bytes(_pdf, 200, headers: {'content-type': 'application/pdf'});
      }));
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) => TextButton(
              onPressed: () => enviarODescargarPdf(c, api,
                  url: urlPdfAsistencias('2026-11-20'), archivo: 'Asistencia-2026-11-20.pdf', titulo: 'PDF del día', texto: textoPdfDelDia('2026-11-20')),
              child: const Text('pdf'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('pdf'));
      await tester.pumpAndSettle();
    }

    /// El disco es de verdad: se espera con `runAsync` hasta que [listo].
    Future<void> esperar(WidgetTester tester, bool Function() listo) async {
      for (var i = 0; i < 100 && !listo(); i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    testWidgets('ofrece las dos cosas, y el PDF ya se está pidiendo', (tester) async {
      await abrir(tester);
      expect(find.text('PDF del día'), findsOneWidget);
      expect(find.text('Asistencia del viernes 20 de noviembre'), findsOneWidget);
      expect(find.byKey(const ValueKey('pdf_whatsapp')), findsOneWidget);
      expect(find.text('Enviar por WhatsApp'), findsOneWidget);
      expect(find.byKey(const ValueKey('pdf_descargar')), findsOneWidget);
      expect(find.text('Lo guardas en el teléfono como Asistencia-2026-11-20.pdf.'), findsOneWidget);
      // Se espera a que termine de bajar, o la prueba acaba con el archivo abierto.
      await esperar(tester, () => File('${tmp.path}/Asistencia-2026-11-20.pdf').existsSync());
      expect(pedidos.single.url.path, endsWith('/mi-panel/asistencias/pdf'), reason: 'se pide al abrir la hoja, como la web');
      expect(pedidos.single.url.queryParameters['fecha'], '2026-11-20');
    });

    testWidgets('«Enviar por WhatsApp» manda el archivo con su texto a la hoja de compartir', (tester) async {
      await abrir(tester);
      await tester.tap(find.byKey(const ValueKey('pdf_whatsapp')));
      await tester.pumpAndSettle();
      await esperar(tester, () => compartido != null);
      expect(compartido!.path, endsWith('Asistencia-2026-11-20.pdf'));
      expect(await tester.runAsync(() => compartido!.readAsBytes()), _pdf);
      expect(textoCompartido, 'Asistencia del viernes 20 de noviembre');
      expect(guardadoComo, isNull);
    });

    testWidgets('«Descargar» lo guarda con su nombre y avisa con «Abrir»', (tester) async {
      await abrir(tester);
      await tester.tap(find.byKey(const ValueKey('pdf_descargar')));
      await tester.pumpAndSettle();
      await esperar(tester, () => guardadoComo != null && find.text('Guardado: Asistencia-2026-11-20.pdf').evaluate().isNotEmpty);
      expect(guardadoComo, 'Asistencia-2026-11-20.pdf');
      expect(bytesGuardados, _pdf);
      expect(find.text('Guardado: Asistencia-2026-11-20.pdf'), findsOneWidget);
      expect(find.text('Abrir'), findsOneWidget);
      expect(compartido, isNull);
    });

    testWidgets('si el PDF no se pudo bajar, lo dice y no guarda nada', (tester) async {
      await abrir(tester, respuesta: respuestaJson({'ok': false, 'msg': 'Sin permiso para ver Asistencias.'}, 403));
      await tester.tap(find.byKey(const ValueKey('pdf_descargar')));
      await tester.pumpAndSettle();
      await esperar(tester, () => find.byType(SnackBar).evaluate().isNotEmpty);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(guardadoComo, isNull);
      expect(compartido, isNull);
    });

    testWidgets('cerrar la hoja sin elegir no comparte ni guarda', (tester) async {
      await abrir(tester);
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      await esperar(tester, () => false);
      expect(find.text('Enviar por WhatsApp'), findsNothing);
      expect(compartido, isNull);
      expect(guardadoComo, isNull);
      expect(find.byType(SnackBar), findsNothing);
    });
  });
}
