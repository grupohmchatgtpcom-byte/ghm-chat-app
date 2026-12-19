import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:chat_ghm/api/api.dart';
import 'package:chat_ghm/modelos/arranque.dart';
import 'package:chat_ghm/modelos/auditoria_previa.dart';
import 'package:chat_ghm/modelos/mensaje.dart';
import 'package:chat_ghm/modelos/observaciones.dart';
import 'package:chat_ghm/pantallas/auditoria_previa.dart';
import 'package:chat_ghm/ui/auditoria_previa_ui.dart';

void main() {
  test('Arranque parsea permisos de Auditoría previa', () {
    final a = Arranque.fromJson({
      'usuario': {'id': 7, 'username': 'auditor', 'nombre': 'Auditor HM'},
      'permisos': {
        'admin': false,
        'administrar': false,
        'crear_grupo': false,
        'crear_privado': true,
        'puede_auditoria_previa': true,
        'puede_ver_auditoria_previa': true,
      },
      'herramientas_propias': <String>[],
    });
    expect(a.puedeAuditoriaPrevia, isTrue);
    expect(a.puedeVerAuditoriaPrevia, isTrue);
  });

  test('Mensaje parsea y serializa auditoria_previa', () {
    final m = Mensaje.fromJson({
      'id': 42,
      'usuario_id': 9,
      'autor_nombre': 'Ana',
      'tipo': 'accion',
      'contenido': '{"titulo":"Pedido #12"}',
      'fecha': '2026-12-19T16:00:00Z',
      'auditoria_previa': {
        'id': 5,
        'estado': 'en_auditoria',
        'motivo': 'Verificar soporte de pago',
        'prioridad': 'alta',
        'enviado_por_nombre': 'Carlos',
      },
    });
    expect(m.enAuditoriaPrevia, isTrue);
    expect(m.auditoriaPrevia?.id, 5);
    expect(m.auditoriaPrevia?.motivo, 'Verificar soporte de pago');
    expect(m.toJson()['auditoria_previa']['estado'], 'en_auditoria');
  });

  test('DatosObservaciones parsea resumen de auditoria_previa', () {
    final d = DatosObservaciones.fromJson({
      'ahora': '2026-12-19T16:00:00Z',
      'alcance': 'todas',
      'puede_resolver': true,
      'yo': 1,
      'auditoria_previa': {
        'listo': true,
        'puede_ver': true,
        'pendientes': 3,
      },
    });
    expect(d.puedeVerAuditoriaPrevia, isTrue);
    expect(d.auditoriaPreviaPendientes, 3);
  });

  testWidgets('BannerAuditoriaPreviaBurbuja muestra bloqueo cuando está en auditoría y estado aprobada', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              BannerAuditoriaPreviaBurbuja(
                auditoria: AuditoriaPreviaMensaje(
                  id: 11,
                  estado: 'en_auditoria',
                  motivo: 'Diferencia en monto',
                  enviadoPorNombre: 'María',
                ),
              ),
              BannerAuditoriaPreviaBurbuja(
                auditoria: AuditoriaPreviaMensaje(
                  id: 12,
                  estado: 'aprobada',
                  motivo: 'Validado',
                  aprobadaPorNombre: 'Presidencia',
                ),
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.text('EN AUDITORÍA PREVIA #11'), findsOneWidget);
    expect(find.text('Bloqueado'), findsOneWidget);
    expect(find.text('Diferencia en monto'), findsOneWidget);
    expect(find.text('AUDITORÍA PREVIA APROBADA #12'), findsOneWidget);
  });

  testWidgets('AuditoriaPreviaVista renderiza tarjetas, filtros y botones según permisos', (tester) async {
    final datos = AuditoriaPreviaDatos.fromJson({
      'es_presidencia_admin': true,
      'puede_aprobar': true,
      'puede_enviar': true,
      'yo': 1,
      'resumen': {'pendientes': 1, 'aprobadas': 0, 'para_mi': 1, 'con_solucion': 1, 'total': 1},
      'personas': {'1': 'Presidencia', '2': 'Carlos'},
      'items': [
        {
          'id': 9,
          'estado': 'en_auditoria',
          'origen_categoria': 'ficha',
          'mensaje_tipo': 'accion',
          'tipo_clave': 'pedido',
          'tipo_label': 'Pedido',
          'conversacion_id': 3,
          'conversacion_nombre': 'Ventas',
          'mensaje_id': 99,
          'titulo': 'Pedido #99',
          'motivo': 'Revisar descuento especial',
          'prioridad': 'alta',
          'enviado_por': 2,
          'asignado_user_id': 1,
          'es_para_mi': true,
          'puede_asignar': true,
          'puede_reportar_solucion': true,
          'solucion_nota': 'Se corrigió el porcentaje.',
          'solucionado_por': 1,
          'solucionado_at': '2026-12-19T16:10:00Z',
        },
      ],
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AuditoriaPreviaVista(
            api: Api(),
            datosIniciales: datos,
          ),
        ),
      ),
    );

    expect(find.text('En auditoría #9'), findsOneWidget);
    expect(find.text('Pedido #99'), findsOneWidget);
    expect(find.text('Motivo: Revisar descuento especial'), findsOneWidget);
    expect(find.text('Asignar'), findsOneWidget);
    expect(find.text('Reportar solución'), findsOneWidget);
    expect(find.text('Aprobar y liberar'), findsOneWidget);
  });
}
