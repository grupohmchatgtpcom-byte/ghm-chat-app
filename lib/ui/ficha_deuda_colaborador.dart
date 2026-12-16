import 'package:flutter/material.dart';

import '../modelos/fichas.dart' show usd, bolivares;
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../pantallas/deudas_colaboradores.dart';
import 'apariencia.dart';
import 'checkin_equipos_comun.dart' show CaraColaborador;
import 'ficha_comun.dart' show txt;
import 'ficha_tarjetas.dart' show ContextoFicha;

/// Tarjeta nativa en el chat para movimientos de CxP de colaboradores (`entidad_tipo == 'deuda_colaborador'`),
/// réplica de `public/chat-deuda-colaborador.js`.
class TarjetaDeudaColaborador extends StatelessWidget {
  const TarjetaDeudaColaborador({super.key, required this.ficha, required this.c});

  final FichaAccion ficha;
  final ContextoFicha c;

  @override
  Widget build(BuildContext context) {
    final s = ficha.snapshot;
    final esCred = (txt(s, 'operacion').isEmpty ? 'credito' : txt(s, 'operacion')) == 'credito';
    final movId = aInt(s['movimiento_id']) > 0 ? aInt(s['movimiento_id']) : ficha.entidadId;
    final colabId = aInt(s['colaborador_id']);
    final folio = txt(s, 'folio').isNotEmpty ? txt(s, 'folio') : 'CXP-${movId > 0 ? movId : ''}';

    final nombre = txt(s, 'colaborador_nombre').isNotEmpty
        ? txt(s, 'colaborador_nombre')
        : (txt(s, 'proveedor').isNotEmpty ? txt(s, 'proveedor') : 'Colaborador');
    final cargo = txt(s, 'colaborador_cargo');
    final cedula = txt(s, 'colaborador_cedula');
    final sub = [if (cargo.isNotEmpty) cargo, if (cedula.isNotEmpty) 'CI $cedula'].join(' · ');
    final foto = txt(s, 'colaborador_foto');

    final tipoNombre = txt(s, 'tipo_deuda_nombre').isNotEmpty
        ? txt(s, 'tipo_deuda_nombre')
        : (esCred ? 'Préstamo / Cargo' : 'Abono a deuda');

    final montoUsd = aNum(s['monto_usd']).toDouble();
    final montoBs = aNum(s['monto_bs']).toDouble();
    final saldoAnt = aNum(s['saldo_anterior']).toDouble();
    final saldoAct = aNum(s['saldo_actual']).toDouble();
    final saldado = aBool(s['saldado']) || saldoAct <= 0.01;

    final concepto = txt(s, 'concepto');
    final referencia = txt(s, 'referencia');
    final observacion = txt(s, 'observacion');
    final cuotas = aInt(s['cuotas_sugeridas']);
    final registradoPor = txt(s, 'registrado_por').isNotEmpty ? txt(s, 'registrado_por') : 'Sistema';
    final fechaCorta = txt(s, 'fecha_corta').isNotEmpty ? txt(s, 'fecha_corta') : txt(s, 'fecha');

    final extras = <String>[
      if (referencia.isNotEmpty) 'Ref: $referencia',
      if (esCred && cuotas > 0) '$cuotas ${cuotas == 1 ? 'cuota sug.' : 'cuotas sug.'}',
      if (observacion.isNotEmpty) observacion,
    ];

    final gradiente = esCred
        ? const [Color(0xFFD97706), Color(0xFFB45309)]
        : const [Color(0xFF16A34A), Color(0xFF15803D)];
    final colorTono = esCred ? pal.oscuro(const Color(0xFFB45309)) : pal.oscuro(const Color(0xFF15803D));
    final fondoChip = esCred ? pal.claro(const Color(0xFFFEF3C7)) : pal.claro(const Color(0xFFDCFCE7));

    return Container(
      key: ValueKey('ficha_deuda_colaborador_${c.mensajeId > 0 ? c.mensajeId : movId}'),
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: pal.borde, width: 1.2),
        boxShadow: const [BoxShadow(color: Color(0x100F172A), blurRadius: 10, offset: Offset(0, 2))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header ámbar o verde con pill de folio
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: gradiente,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: const Color(0x38FFFFFF),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Text(
                    esCred ? '↑' : '↓',
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Colors.white),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        esCred ? 'CRÉDITO · SUMÓ DEUDA' : 'DÉBITO · PAGO / ABONO',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                          color: Color(0xEBFFFFFF),
                          height: 1.15,
                        ),
                      ),
                      const SizedBox(height: 1),
                      const Text(
                        'CxP de colaboradores',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: Colors.white, height: 1.2),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: const Color(0x33FFFFFF),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    folio,
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),

          Padding(
            padding: const EdgeInsets.all(13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Bloque del colaborador
                Container(
                  padding: const EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(
                    border: Border(bottom: BorderSide(color: pal.rayaSuave)),
                  ),
                  child: Row(
                    children: [
                      CaraColaborador(api: c.api, foto: foto, nombre: nombre, lado: 40),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              nombre,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: pal.tinta),
                            ),
                            if (sub.isNotEmpty) ...[
                              const SizedBox(height: 1),
                              Text(
                                sub,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 11.5, color: pal.gris),
                              ),
                            ],
                            const SizedBox(height: 4),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: fondoChip,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                tipoNombre,
                                style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: colorTono),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // Monto USD + Bs
                const SizedBox(height: 10),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.end,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Text(
                      '${esCred ? '+' : '-'}${usd(montoUsd)}',
                      style: TextStyle(
                        fontSize: 25,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.6,
                        color: colorTono,
                        height: 1.1,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    if (montoBs > 0)
                      Text(
                        bolivares(montoBs),
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: pal.gris,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                  ],
                ),

                // Franja Saldo anterior → Saldo actual
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                  decoration: BoxDecoration(
                    color: pal.superficie,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Saldo anterior', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: pal.gris)),
                            const SizedBox(height: 1),
                            Text(
                              usd(saldoAnt),
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: pal.tinta,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Text('→', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: pal.gris2)),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text('Saldo actual', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: pal.gris)),
                            const SizedBox(height: 1),
                            Text(
                              saldado ? '✓ Saldado (\$0,00)' : usd(saldoAct),
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                color: saldado ? pal.oscuro(const Color(0xFF15803D)) : pal.oscuro(const Color(0xFFB45309)),
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // Concepto + extras
                if (concepto.isNotEmpty || extras.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  if (concepto.isNotEmpty)
                    Text(
                      concepto,
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: pal.tinta, height: 1.35),
                    ),
                  if (extras.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      extras.join(' · '),
                      style: TextStyle(fontSize: 11.5, color: pal.gris, height: 1.35),
                    ),
                  ],
                ],

                // Meta: Por + fecha
                const SizedBox(height: 9),
                Container(
                  padding: const EdgeInsets.only(top: 8),
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: pal.rayaSuave)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Por: $registradoPor',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: pal.gris),
                        ),
                      ),
                      if (fechaCorta.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Text(
                          fechaCorta,
                          style: TextStyle(
                            fontSize: 11,
                            color: pal.gris,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                // Botón Ver estado de cuenta
                const SizedBox(height: 9),
                Material(
                  color: pal.superficie,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                    side: BorderSide(color: pal.borde),
                  ),
                  child: InkWell(
                    key: const ValueKey('dcol_btn_estado_cuenta'),
                    borderRadius: BorderRadius.circular(11),
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => DeudasColaboradoresPantalla(
                            api: c.api,
                            colaboradorInicial: colabId,
                          ),
                        ),
                      );
                    },
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 38),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        child: Center(
                          child: Text(
                            '📋 Ver estado de cuenta',
                            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: pal.tinta),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
