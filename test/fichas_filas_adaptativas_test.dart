import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/modelos/fichas.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/ui/ficha_comun.dart';
import 'package:chat_ghm/ui/ficha_tarjetas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

import 'apoyo.dart';

Api _apiStub() => Api(cliente: MockClient((_) async => respuestaJson({'ok': true, 'fichas': {}, 'estados': {}})));

Widget _envolverEnBurbuja(Widget child, {double ancho = 280}) => MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Center(
            child: SizedBox(width: ancho, child: child),
          ),
        ),
      ),
    );

void main() {
  testWidgets('FilaDatoFicha apila valores largos a todo el ancho y conserva valores cortos en fila', (tester) async {
    const motivoLargo = 'AJUSTE DE STOCK. 1X1 CON EL REFRIGERANTE CLARK 20/80 VERDE GALON CON EL CODIGO 2136.';
    await tester.pumpWidget(_envolverEnBurbuja(
      const Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilaDatoFicha(etiqueta: 'Motivo', valorTexto: motivoLargo),
          FilaDatoFicha(etiqueta: 'Factura', valorTexto: 'F-000981'),
        ],
      ),
    ));

    // Valor largo: "Motivo" en 1 sola línea (sin apilarse en vertical) y valor debajo usando todo el ancho.
    final rectMotivo = tester.getRect(find.text('Motivo'));
    final rectValorLargo = tester.getRect(find.text(motivoLargo));
    expect(rectMotivo.height, lessThan(25), reason: 'La etiqueta Motivo no debe partirse en vertical');
    expect(rectValorLargo.top, greaterThanOrEqualTo(rectMotivo.bottom), reason: 'Un motivo largo debe ir debajo de la etiqueta');
    expect(rectValorLargo.width, greaterThan(220), reason: 'Un motivo largo debe aprovechar todo el ancho de la ficha');

    // Valor corto: en una sola fila horizontal.
    final rectFactura = tester.getRect(find.text('Factura'));
    final rectNum = tester.getRect(find.text('F-000981'));
    expect(rectFactura.height, lessThan(25));
    expect((rectNum.top - rectFactura.top).abs(), lessThan(6), reason: 'Un dato corto sigue alineado en la misma fila');
  });

  testWidgets('TarjetaInventario con motivo largo en burbuja estrecha no comprime "Motivo" ni alarga de más', (tester) async {
    const motivoLargo = 'AJUSTE DE STOCK. 1X1 CON EL REFRIGERANTE CLARK 20/80 VERDE GALON CON EL CODIGO 2136.';
    final ficha = FichaAccion(
      clave: 'descarga',
      entidadTipo: 'descarga',
      entidadId: 180,
      snapshot: {
        'formato': 'evento',
        'evento': 'autorizada',
        'titulo': 'Solicitud de descarga #180',
        'emoji': '📦',
        'color_cab': '#334155',
        'id': 180,
        'numero': 'Descarga #180',
        'tienda': 'GHM OIL R.L.',
        'solicitante': 'DIOFELIX RIVAS',
        'estado': 'Autorizada por Dirección',
        'estado_color': 'warning',
        'contraparte_et': 'Motivo',
        'contraparte': motivoLargo,
        'productos': 1,
        'unidades': '1',
        'lineas': [
          {'producto': 'REFRIGERANTE CLARK COOLANT 50/50 VERDE GALON 3.78LT', 'cantidad': '1'},
        ],
        'cuando': '27/11/2026 8:57 pm',
        'link': '/descargas/180',
      },
    );

    await tester.pumpWidget(_envolverEnBurbuja(
      TarjetaFicha(ficha: ficha, contexto: ContextoFicha(api: _apiStub(), mensajeId: 1, enHilo: true)),
      ancho: 280,
    ));
    await tester.pump();

    expect(tester.takeException(), isNull);
    final rectMotivo = tester.getRect(find.text('Motivo'));
    final rectValor = tester.getRect(find.text(motivoLargo));
    expect(rectMotivo.height, lessThan(25));
    expect(rectValor.top, greaterThanOrEqualTo(rectMotivo.bottom));
    expect(rectValor.width, greaterThan(220));
  });

  testWidgets('Movimiento de caja con valores y cambios largos apila a todo el ancho sin aplastar etiquetas', (tester) async {
    const cuentaLarga = 'BANCO NACIONAL DE CREDITO CUENTA CORRIENTE PRINCIPAL 0191';
    const beneficiarioLargo = 'INVERSIONES Y DISTRIBUIDORA AUTOMOTRIZ DE VENEZUELA C.A.';
    final mov = FichaAccion(
      clave: 'gasto',
      entidadTipo: 'gasto',
      entidadId: 55,
      snapshot: {
        'formato': 'movimiento',
        'id': 55,
        'tipo': 'Ingreso',
        'titulo': 'Ingreso editado',
        'descripcion': 'Compra de repuestos para flota',
        'monto': '\$ 250,00',
        'entra': true,
        'cuenta': cuentaLarga,
        'beneficiario': beneficiarioLargo,
        'tasa': '54,20',
        'cambios': [
          {'que': 'Descripción', 'antes': 'Repuestos varios del mes', 'despues': 'Compra de repuestos completos para flota norte'},
        ],
      },
    );

    await tester.pumpWidget(_envolverEnBurbuja(
      TarjetaFicha(ficha: mov, contexto: ContextoFicha(api: _apiStub(), mensajeId: 2, enHilo: true)),
      ancho: 280,
    ));
    await tester.pump();

    expect(tester.takeException(), isNull);
    final rectCuenta = tester.getRect(find.text('Cuenta'));
    final rectCuentaVal = tester.getRect(find.text(cuentaLarga));
    expect(rectCuenta.height, lessThan(25));
    expect(rectCuentaVal.top, greaterThanOrEqualTo(rectCuenta.bottom));
    expect(rectCuentaVal.width, greaterThan(220));
    expect(tester.getRect(find.text('Beneficiario')).height, lessThan(25));
  });

  testWidgets('Cierre de caja con cambio largo no aplasta etiqueta ni desborda', (tester) async {
    final cierre = FichaAccion(
      clave: 'cierre_caja',
      entidadTipo: 'cierre_caja',
      entidadId: 77,
      snapshot: {
        'formato': 'evento',
        'id': 77,
        'titulo': 'Caja modificada',
        'tiendas': 'GHM OIL R.L.',
        'operaciones': '1.200,00',
        'total': '1.200,00',
        'diferencia': '0,00',
        'cambios': [
          {'que': 'Observación de caja', 'antes': 'Faltaba soporte de pago móvil', 'despues': 'Soporte de pago móvil Banesco adjuntado y conciliado'},
        ],
      },
    );

    await tester.pumpWidget(_envolverEnBurbuja(
      TarjetaFicha(ficha: cierre, contexto: ContextoFicha(api: _apiStub(), mensajeId: 3, enHilo: true)),
      ancho: 280,
    ));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(tester.getRect(find.text('Observación de caja')).height, lessThan(25));
  });

  testWidgets('Check-in diario con respuestas largas no aplasta preguntas ni desborda', (tester) async {
    final checkin = FichaAccion(
      clave: 'checkin_diario',
      entidadTipo: 'checkin_diario',
      entidadId: 12,
      snapshot: {
        'vehiculo': 'Ford Cargo 815',
        'placa': 'A12BC3D',
        'alertas': 1,
        'por': 'Carlos Mendoza',
        'fecha': '2026-11-27',
        'hora': '8:15 am',
        'respuestas': [
          {'p': 'Estado de cauchos traseros', 'r': 'Requiere cambio urgente por desgaste irregular en ambos lados', 'mal': true},
          {'p': 'Luces', 'r': 'Bien', 'mal': false},
        ],
      },
    );

    await tester.pumpWidget(_envolverEnBurbuja(
      TarjetaFicha(ficha: checkin, contexto: ContextoFicha(api: _apiStub(), mensajeId: 4, enHilo: true)),
      ancho: 280,
    ));
    await tester.pump();

    expect(tester.takeException(), isNull);
    const respLarga = '⚠️ Requiere cambio urgente por desgaste irregular en ambos lados';
    final rectPreg = tester.getRect(find.text('Estado de cauchos traseros').first);
    final rectResp = tester.getRect(find.text(respLarga));
    expect(rectPreg.width, greaterThan(220), reason: 'La pregunta con respuesta larga debe usar todo el ancho');
    expect(rectResp.top, greaterThanOrEqualTo(rectPreg.bottom), reason: 'Una respuesta larga se apila debajo de la pregunta');
    expect(rectResp.width, greaterThan(220), reason: 'La respuesta larga debe usar todo el ancho');
  });

  testWidgets('Traslado con chofer largo no aplasta estado ni desborda', (tester) async {
    final traslado = FichaAccion(
      clave: 'traslado',
      entidadTipo: 'traslado',
      entidadId: 44,
      snapshot: {
        'id': 44,
        'folio': 'TR-0044',
        'titulo': 'En ruta',
        'origen': 'Almacén Principal',
        'destino': 'GHM OIL R.L.',
        'paso': 4,
        'estado_label': 'En tránsito a tienda destino',
        'chofer': 'FRANCISCO JAVIER RODRIGUEZ PEREIRA',
      },
    );

    await tester.pumpWidget(_envolverEnBurbuja(
      TarjetaFicha(ficha: traslado, contexto: ContextoFicha(api: _apiStub(), mensajeId: 5, enHilo: true)),
      ancho: 280,
    ));
    await tester.pump();

    expect(tester.takeException(), isNull);
    final rectEstado = tester.getRect(find.text('En tránsito a tienda destino'));
    final rectChofer = tester.getRect(find.textContaining('FRANCISCO JAVIER RODRIGUEZ PEREIRA'));
    expect(rectChofer.top, greaterThanOrEqualTo(rectEstado.bottom), reason: 'Con chofer largo, el Wrap baja el chofer sin aplastar el estado');
  });
}
