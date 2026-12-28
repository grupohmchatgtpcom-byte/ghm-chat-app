import 'dart:convert';
import 'dart:typed_data';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/api/pdf_ficha_credito.dart';
import 'package:chat_ghm/pantallas/mis_clientes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'apoyo.dart';

void main() {
  testWidgets(
      'FichaClientePantalla muestra estado en Resumen, abre pestaña Ficha de crédito, guarda en vivo y exporta PDF A4 oficial',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    Map<String, String>? postCampos;
    Uint8List? pdfGenerado;
    String? pdfNombre;

    final api = Api(
      cliente: MockClient((r) async {
        final p = r.url.path;
        if (p.endsWith('/rutas/chat/ficha/88') && r.method == 'GET') {
          return respuestaJson({
            'ok': true,
            'success': 1,
            'moneda': '\$',
            'deuda': 140.5,
            'ultima_visita': '2026-12-20',
            'dias_sin_visitar': 8,
            'cliente': {
              'id': 88,
              'codigo': 'CO0088',
              'nombre': 'Inversiones El Faro C.A.',
              'rif': 'J-40111222-3',
              'telefono': '0414-5559988',
              'direccion': 'Av. Bolívar local 4, Valencia',
              'vendedor': 'Carlos Pérez',
              'tiene_ubicacion': true,
              'entrega': 'Av. Bolívar',
            },
            'expediente_disponible': true,
            'expediente_puede_subir': true,
            'expediente': {
              'obligatorios_total': 7,
              'obligatorios_listos': 7,
              'completo': true,
              'faltan': const [],
              'archivos': const {},
            },
            'expediente_slots': {'documentos': const {}, 'fotos': const {}},
            'ficha_disponible': true,
            'ficha_puede_llenar': true,
            'ficha_imprimir_url': 'https://sistema.grupohmvenezuela.com/clientes/88/ficha-credito/imprimir',
            'ficha_credito_aprobado': null,
            'ficha_estado': {
              'existe': false,
              'completa': false,
              'faltan': const [
                'Tipo de negocio',
                'Punto de referencia',
                'Nombre del contacto 1',
                'Cargo del contacto 1',
                'Referencia comercial (mín. 1)',
              ],
              'llenos': 0,
              'total': 9,
            },
            'ficha_credito': {
              'id': null,
              'contact_id': 88,
              'fecha': '2026-12-28',
              'vendedor_nombre': 'Carlos Pérez',
              'codigo_cliente': 'CO0088',
              'razon_social': 'Inversiones El Faro C.A.',
              'direccion': 'Av. Bolívar local 4, Valencia',
              'tipo_negocio': '',
              'punto_referencia': '',
              'rif': 'J-40111222-3',
              'telefono_1': '0414-5559988',
              'telefono_2': '',
              'contacto_1_nombre': '',
              'contacto_1_cargo': '',
              'contacto_2_nombre': '',
              'contacto_2_cargo': '',
              'referencias_comerciales': const [],
              'propuesta_venta': const [],
              'propuesta_total': 0,
              'numero_cotizacion': '',
              'dias_solicitados': null,
              'monto_solicitado': null,
              'aprobadores': const [
                {'nombre_apellido': 'Lismaury Gómez', 'firma_ci': 'V-18000111'},
              ],
              'actualizado_por': '',
              'actualizado_en': '',
            },
            'facturas': const [],
            'documentos': const [],
            'pop': const [],
          });
        }
        if (p.endsWith('/clientes/88/ficha-credito') && r.method == 'POST') {
          postCampos = Uri.splitQueryString(r.body);
          return respuestaJson({
            'success': 1,
            'msg': 'Ficha de crédito de Inversiones El Faro C.A. guardada y completa.',
            'estado': {
              'existe': true,
              'completa': true,
              'faltan': const [],
              'llenos': 9,
              'total': 9,
            },
            'ficha': {
              'id': 12,
              'contact_id': 88,
              'fecha': postCampos!['fecha'] ?? '2026-12-28',
              'vendedor_nombre': postCampos!['vendedor_nombre'] ?? '',
              'codigo_cliente': postCampos!['codigo_cliente'] ?? '',
              'razon_social': postCampos!['razon_social'] ?? '',
              'direccion': postCampos!['direccion'] ?? '',
              'tipo_negocio': postCampos!['tipo_negocio'] ?? '',
              'punto_referencia': postCampos!['punto_referencia'] ?? '',
              'rif': postCampos!['rif'] ?? '',
              'telefono_1': postCampos!['telefono_1'] ?? '',
              'telefono_2': postCampos!['telefono_2'] ?? '',
              'contacto_1_nombre': postCampos!['contacto_1_nombre'] ?? '',
              'contacto_1_cargo': postCampos!['contacto_1_cargo'] ?? '',
              'contacto_2_nombre': '',
              'contacto_2_cargo': '',
              'referencias_comerciales': [
                {
                  'marcas': postCampos!['referencias_comerciales[0][marcas]'] ?? '',
                  'distribuidor': postCampos!['referencias_comerciales[0][distribuidor]'] ?? '',
                  'confirmada_por': postCampos!['referencias_comerciales[0][confirmada_por]'] ?? '',
                },
              ],
              'propuesta_venta': [
                {
                  'nombre': postCampos!['propuesta_venta[0][nombre]'] ?? '',
                  'marca': postCampos!['propuesta_venta[0][marca]'] ?? '',
                  'cant': 4,
                  'precio_unitario': 25.0,
                  'total': 100.0,
                },
              ],
              'propuesta_total': 100.0,
              'numero_cotizacion': postCampos!['numero_cotizacion'] ?? '',
              'dias_solicitados': 15,
              'monto_solicitado': 500.0,
              'aprobadores': const [
                {'nombre_apellido': 'Lismaury Gómez', 'firma_ci': 'V-18000111'},
              ],
              'actualizado_por': 'Carlos Pérez',
              'actualizado_en': '28/12/2026 9:10 am',
            },
            'credito': {
              'dias': 15,
              'monto': 500.0,
              'por': 'Dirección',
              'cuando': '28/12/2026 9:12 am',
            },
          });
        }
        return respuestaJson({'ok': true, 'visitas': const []});
      }),
    )..token = 'tok-88';

    await tester.pumpWidget(
      MaterialApp(
        home: FichaClientePantalla(
          api: api,
          cliente: 88,
          alExportarPdfFicha: (bytes, nombre, compartir) async {
            pdfGenerado = bytes;
            pdfNombre = nombre;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. En Resumen aparece la pestaña 📝 Ficha (0/9), la fila «Sin llenar» y el botón rápido «📝 Llenar ficha (0/9)».
    expect(find.text('📝 Ficha (0/9)'), findsOneWidget);
    expect(find.text('⚠️ Sin llenar (0/9)'), findsOneWidget);
    expect(find.byKey(const ValueKey('mc_ir_ficha_credito')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('mc_ir_ficha_credito')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('fc_estado_banner')), findsOneWidget);
    expect(find.text('Sin aprobar'), findsOneWidget);

    // 2. Completar los campos obligatorios faltantes, referencia comercial, solicitud y propuesta de venta.
    await tester.enterText(find.byKey(const ValueKey('fc_tipo_negocio')), 'Autorepuestos');
    await tester.enterText(find.byKey(const ValueKey('fc_punto_referencia')), 'Frente a la plaza Bolívar');
    await tester.enterText(find.byKey(const ValueKey('fc_contacto_1_nombre')), 'José Morales');
    await tester.enterText(find.byKey(const ValueKey('fc_contacto_1_cargo')), 'Propietario');

    final lista = find.byKey(const ValueKey('fc_lista'));
    final scroller = find.descendant(of: lista, matching: find.byType(Scrollable)).first;
    await tester.scrollUntilVisible(find.byKey(const ValueKey('fc_ref_0_marcas')), 220, scrollable: scroller);
    await tester.enterText(find.byKey(const ValueKey('fc_ref_0_marcas')), 'Shell, Bosch');
    await tester.enterText(find.byKey(const ValueKey('fc_ref_0_distribuidor')), 'Lubricantes Centro');
    await tester.enterText(find.byKey(const ValueKey('fc_ref_0_confirmada')), 'María Rojas');

    await tester.scrollUntilVisible(find.byKey(const ValueKey('fc_dias_solicitados')), 220, scrollable: scroller);
    await tester.enterText(find.byKey(const ValueKey('fc_dias_solicitados')), '15');
    await tester.enterText(find.byKey(const ValueKey('fc_monto_solicitado')), '500');
    await tester.enterText(find.byKey(const ValueKey('fc_numero_cotizacion')), 'COT-2026/0991');

    await tester.scrollUntilVisible(find.byKey(const ValueKey('fc_expansion_propuesta')), 220, scrollable: scroller);
    await tester.tap(find.text('Productos de la propuesta'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.byKey(const ValueKey('fc_prop_0_nombre')), 220, scrollable: scroller);
    await tester.enterText(find.byKey(const ValueKey('fc_prop_0_nombre')), 'Aceite 20W50 Mineral');
    await tester.enterText(find.byKey(const ValueKey('fc_prop_0_marca')), 'Shell');
    await tester.enterText(find.byKey(const ValueKey('fc_prop_0_cant')), '4');
    await tester.enterText(find.byKey(const ValueKey('fc_prop_0_precio')), '25');
    await tester.pumpAndSettle();

    // 3. Guardar ficha y verificar campos enviados + actualización en vivo del contador de pestaña (9/9) y aprobación.
    await tester.tap(find.byKey(const ValueKey('fc_btn_guardar')));
    await tester.pumpAndSettle();

    expect(postCampos, isNotNull);
    expect(postCampos!['tipo_negocio'], 'Autorepuestos');
    expect(postCampos!['punto_referencia'], 'Frente a la plaza Bolívar');
    expect(postCampos!['contacto_1_nombre'], 'José Morales');
    expect(postCampos!['contacto_1_cargo'], 'Propietario');
    expect(postCampos!['referencias_comerciales[0][marcas]'], 'Shell, Bosch');
    expect(postCampos!['referencias_comerciales[0][distribuidor]'], 'Lubricantes Centro');
    expect(postCampos!['propuesta_venta[0][nombre]'], 'Aceite 20W50 Mineral');
    expect(postCampos!['propuesta_venta[0][cant]'], '4');
    expect(postCampos!['propuesta_venta[0][precio_unitario]'], '25');
    expect(postCampos!['aprobadores[0][nombre_apellido]'], 'Lismaury Gómez');

    expect(find.text('📝 Ficha (9/9)'), findsOneWidget);

    // 4. Exportar PDF y validar cabecera PDF-1.4 y contenido clave.
    final posScroller = find.descendant(
      of: find.byKey(const ValueKey('fc_lista')),
      matching: find.byType(Scrollable),
    ).first;
    tester.state<ScrollableState>(posScroller).position.jumpTo(0);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('fc_btn_exportar_pdf')));
    await tester.pumpAndSettle();

    expect(pdfGenerado, isNotNull);
    expect(pdfNombre, contains('Ficha_Credito_CO0088'));
    final textoPdf = latin1.decode(pdfGenerado!);
    expect(textoPdf.startsWith('%PDF-1.4'), isTrue);
    expect(textoPdf, contains('FICHA DE CR'));
    expect(textoPdf, contains('Inversiones El Faro C.A.'));
    expect(textoPdf, contains('Shell, Bosch'));
    expect(textoPdf, contains('Aceite 20W50 Mineral'));
  });

  testWidgets('FichaClientePantalla en modo solo lectura oculta botón Guardar y muestra aviso claro', (tester) async {
    final api = Api(
      cliente: MockClient((r) async {
        return respuestaJson({
          'ok': true,
          'success': 1,
          'cliente': {'id': 90, 'nombre': 'Repuestos Oriente', 'rif': 'J-29999888-1', 'telefono': '0412-1112233', 'direccion': 'Maturín'},
          'expediente_disponible': false,
          'ficha_disponible': true,
          'ficha_puede_llenar': false,
          'ficha_credito_aprobado': {'dias': 21, 'monto': 1200, 'por': 'Dirección', 'cuando': '27/12/2026'},
          'ficha_estado': {'existe': true, 'completa': true, 'faltan': const [], 'llenos': 9, 'total': 9},
          'ficha_credito': {
            'id': 5,
            'contact_id': 90,
            'fecha': '2026-12-27',
            'razon_social': 'Repuestos Oriente',
            'rif': 'J-29999888-1',
            'tipo_negocio': 'Autorepuestos',
            'direccion': 'Maturín',
            'punto_referencia': 'Centro',
            'telefono_1': '0412-1112233',
            'contacto_1_nombre': 'Ana Silva',
            'contacto_1_cargo': 'Gerente',
            'referencias_comerciales': const [
              {'marcas': 'Duncan', 'distribuidor': 'Baterías Oriente', 'confirmada_por': 'Pedro'},
            ],
            'propuesta_venta': const [],
            'aprobadores': const [],
          },
          'facturas': const [],
          'documentos': const [],
          'pop': const [],
        });
      }),
    )..token = 'tok-90';

    await tester.pumpWidget(
      MaterialApp(
        home: FichaClientePantalla(
          api: api,
          cliente: 90,
          abrirFichaCredito: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('fc_solo_lectura_banner')), findsOneWidget);
    expect(find.byKey(const ValueKey('fc_btn_guardar')), findsNothing);
    expect(find.byKey(const ValueKey('fc_btn_exportar_pdf')), findsOneWidget);
    expect(find.textContaining('21 días'), findsWidgets);

    final bytes = PdfFichaCredito.generar(
      ficha: const {'razon_social': 'Repuestos Oriente', 'rif': 'J-29999888-1'},
      estado: const {'existe': true, 'completa': true, 'llenos': 9, 'total': 9},
      creditoAprobado: const {'dias': 21, 'monto': 1200, 'por': 'Dirección', 'cuando': '27/12/2026'},
    );
    expect(bytes.length, greaterThan(600));
  });
}
