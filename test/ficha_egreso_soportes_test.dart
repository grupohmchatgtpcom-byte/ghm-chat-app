import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/estado/egresos_estado.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/pantallas/ficha_tramite.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'apoyo.dart';

FichaAccion fichaEgreso(Map<String, dynamic> snap) => FichaAccion(
      clave: 'egreso',
      entidadTipo: 'egreso',
      entidadId: 77,
      snapshot: {
        'gasto_id': 77,
        'descripcion': 'Pago de servicio eléctrico',
        'forma_pago': 'transferencia',
        'total_bs': 2500,
        'monto_usd': 50,
        'estado': 'registrado',
        ...snap,
      },
    );

void main() {
  setUp(() {
    EstadosEgresos.olvidar();
  });

  testWidgets('ficha de egreso con soportes_detalle (pago + factura) los muestra en la tarjeta del chat', (tester) async {
    final api = Api(
      cliente: MockClient((_) async => respuestaJson({'success': true, 'egresos': {}})),
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: SizedBox(
            width: 360,
            child: TarjetaFicha(
              ficha: fichaEgreso({
                'soportes_detalle': [
                  {'etiqueta': 'Pago / referencia', 'url': '/uploads/chat/pago_77.pdf', 'pdf': true},
                  {'etiqueta': 'Factura', 'url': '/uploads/chat/factura_77.pdf', 'pdf': true},
                ],
              }),
              contexto: ContextoFicha(api: api, conv: 10),
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('🧾 Soportes (2) · Pago y Factura'), findsOneWidget);
    expect(find.text('Pago / referencia'), findsOneWidget);
    expect(find.text('Factura'), findsOneWidget);
    expect(find.text('📄 Ver PDF'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('ficha de egreso con lista simple soportes o un soporte único también funciona sin errores', (tester) async {
    final api = Api(
      cliente: MockClient((_) async => respuestaJson({'success': true, 'egresos': {}})),
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: SizedBox(
            width: 360,
            child: Column(
              children: [
                TarjetaFicha(
                  ficha: fichaEgreso({
                    'soportes': ['/uploads/chat/a.pdf', '/uploads/chat/b.pdf'],
                  }),
                  contexto: ContextoFicha(api: api, conv: 10),
                ),
                const SizedBox(height: 12),
                TarjetaFicha(
                  ficha: fichaEgreso({
                    'comprobante': '/uploads/chat/unico.pdf',
                  }),
                  contexto: ContextoFicha(api: api, conv: 10),
                ),
              ],
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('🧾 Soportes (2) · Pago y Factura'), findsOneWidget);
    expect(find.text('🧾 Soporte de Pago / Referencia'), findsOneWidget);
    expect(find.text('Ver completo ↗'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('FichaTramitePantalla muestra ambos soportes (pago y factura) con sus etiquetas', (tester) async {
    final api = Api(
      cliente: MockClient((r) async {
        return respuestaJson({
          'ok': true,
          'mensaje_id': 9,
          'clave': 'egreso',
          'entidad_tipo': 'egreso',
          'entidad_id': 77,
          'snapshot': {
            'descripcion': 'Pago de internet',
            'forma_pago': 'transferencia',
            'total_bs': 1500,
            'tasa': 50,
            'soportes_detalle': [
              {'etiqueta': 'Pago / referencia', 'url': '/uploads/chat/pago_ref.pdf', 'pdf': true},
              {'etiqueta': 'Factura', 'url': '/uploads/chat/factura_prov.pdf', 'pdf': true},
            ],
          },
          'detalles_completos': {
            'descripcion': 'Pago de internet',
            'forma_pago': 'transferencia',
            'total_bs': 1500,
            'tasa': 50,
          },
          'adjunto': {
            'ruta_relativa': 'uploads/chat/pago_ref.pdf',
            'nombre_original': 'pago_ref.pdf',
          },
          'tasa_bcv': 50,
          'total_bs': 1500,
          'estado_vivo': 'REGISTRADO',
          'acciones_disponibles': const [],
        });
      }),
    );

    await tester.pumpWidget(MaterialApp(
      home: FichaTramitePantalla(api: api, mensajeId: 9, entidadTipo: 'egreso', entidadId: 77),
    ));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('📎 SOPORTES ADJUNTOS (2)'), 200);
    expect(find.text('📎 SOPORTES ADJUNTOS (2)'), findsOneWidget);
    expect(find.text('Pago / referencia'), findsOneWidget);
    expect(find.text('Factura'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('factura_prov.pdf'), 200);
    expect(find.text('pago_ref.pdf'), findsOneWidget);
    expect(find.text('factura_prov.pdf'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
