import 'dart:convert';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:chat_ghm/ui/galeria_soportes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Api _apiFalsa() => Api(
      cliente: MockClient((req) async => http.Response(jsonEncode({'ok': true, 'fichas': {}, 'estados': {}}), 200)),
    )..token = 'tok-test';

Widget _envolver(Widget hijo) => MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: SizedBox(width: 340, child: hijo),
        ),
      ),
    );

void main() {
  testWidgets('TarjetaInventario muestra GaleriaSoportes para solicitud_carga con fotos y PDF', (tester) async {
    final api = _apiFalsa();
    final ficha = FichaAccion(
      clave: 'solicitud_carga',
      entidadTipo: 'solicitud_carga',
      entidadId: 77,
      snapshot: {
        'id': 77,
        'numero': 'SC2026/0077',
        'tienda': 'GHM OIL',
        'estado': 'Solicitud',
        'estado_color': 'info',
        'fotos': [
          {'url': '/uploads/media/foto1.jpg', 'pdf': false, 'nombre': 'Foto de mercancía'},
          {'url': '/uploads/media/doc1.pdf', 'pdf': true, 'nombre': 'Documento'},
        ],
      },
    );

    await tester.pumpWidget(_envolver(TarjetaFicha(
      ficha: ficha,
      contexto: ContextoFicha(api: api, mensajeId: 1, conv: 1, enHilo: true),
    )));

    expect(find.byKey(const ValueKey('ficha_inventario_fotos')), findsOneWidget);
    expect(find.byType(GaleriaSoportes), findsOneWidget);
    expect(find.textContaining('PDF'), findsOneWidget);
  });

  testWidgets('TarjetaInventario muestra GaleriaSoportes para conteo con path y miniatura', (tester) async {
    final api = _apiFalsa();
    final ficha = FichaAccion(
      clave: 'conteo',
      entidadTipo: 'conteo',
      entidadId: 88,
      snapshot: {
        'id': 88,
        'numero': 'Conteo #88',
        'tienda': 'GHM OIL',
        'estado': 'Por aceptar en la tienda',
        'estado_color': 'info',
        'productos': 1,
        'fotos': [
          {'path': 'inventory_count/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.jpg', 'url': '/inventory-counts/photo?p=inventory_count/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.jpg', 'pdf': false},
        ],
      },
    );

    await tester.pumpWidget(_envolver(TarjetaFicha(
      ficha: ficha,
      contexto: ContextoFicha(api: api, mensajeId: 2, conv: 1, enHilo: true),
    )));

    expect(find.byKey(const ValueKey('ficha_inventario_fotos')), findsOneWidget);
    expect(find.byType(GaleriaSoportes), findsOneWidget);
  });

  testWidgets('TarjetaVisita muestra GaleriaSoportes con todas las fotos', (tester) async {
    final api = _apiFalsa();
    final ficha = FichaAccion(
      clave: 'visita',
      entidadTipo: 'visita',
      entidadId: 99,
      snapshot: {
        'visita_id': 99,
        'cliente': 'Cliente Demo',
        'vendedor': 'Vendedor Demo',
        'fotos': ['uploads/sigeh/visitas/v1.jpg', 'uploads/sigeh/visitas/v2.jpg', 'uploads/sigeh/visitas/v3.jpg'],
      },
    );

    await tester.pumpWidget(_envolver(TarjetaFicha(
      ficha: ficha,
      contexto: ContextoFicha(api: api, mensajeId: 3, conv: 1, enHilo: true),
    )));

    expect(find.byKey(const ValueKey('ficha_visita_fotos')), findsOneWidget);
    expect(find.byType(GaleriaSoportes), findsOneWidget);
  });

  testWidgets('TarjetaCierreFlujo muestra GaleriaSoportes cuando trae soportes_reales', (tester) async {
    final api = _apiFalsa();
    final ficha = FichaAccion(
      clave: 'cierre_flujo',
      entidadTipo: 'cierre_flujo',
      entidadId: 12,
      snapshot: {
        'formato': 'cierre_flujo',
        'id': 12,
        'fecha': '07/12/2026',
        'n': 1,
        'totales': {'ingresos_bs': 'Bs 100,00', 'egresos_bs': 'Bs 0,00', 'ingresos_usd': '\$ 10,00', 'egresos_usd': '\$ 0,00'},
        'soportes_reales': [
          {'etiqueta': 'Banesco', 'url': '/uploads/gastos/sop1.jpg', 'pdf': false},
        ],
      },
    );

    await tester.pumpWidget(_envolver(TarjetaFicha(
      ficha: ficha,
      contexto: ContextoFicha(api: api, mensajeId: 4, conv: 1, enHilo: true),
    )));

    expect(find.byKey(const ValueKey('ficha_cierre_flujo_fotos')), findsOneWidget);
    expect(find.byType(GaleriaSoportes), findsOneWidget);
  });

  testWidgets('TarjetaAsistencia muestra GaleriaSoportes cuando las marcas tienen foto', (tester) async {
    final api = _apiFalsa();
    final ficha = FichaAccion(
      clave: 'aviso_asistencia',
      entidadTipo: 'asistencia',
      entidadId: 55,
      snapshot: {
        'id': 55,
        'evento': 'marcada',
        'colaborador': 'Juan Pérez',
        'fecha': '07/12/2026',
        'marcas': [
          {'tipo': 'Entrada', 'hora': '8:00 am', 'foto': '/uploads/asistencia/2026/12/07/f1.jpg'},
        ],
      },
    );

    await tester.pumpWidget(_envolver(TarjetaFicha(
      ficha: ficha,
      contexto: ContextoFicha(api: api, mensajeId: 5, conv: 1, enHilo: true),
    )));

    expect(find.byKey(const ValueKey('ficha_asistencia_fotos')), findsOneWidget);
    expect(find.byType(GaleriaSoportes), findsOneWidget);
  });
}
