import 'package:flutter/material.dart';

import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../pantallas/vehiculos_panel.dart';
import '../pantallas/visor_imagenes.dart';
import 'apariencia.dart';
import 'ficha_cambio_negociacion.dart' show colorDeHex;
import 'ficha_checkin_equipo.dart' show DatosDeFicha, FotoDeCheckin, RecuadroFicha;
import 'ficha_comun.dart';
import 'ficha_tarjetas.dart' show ContextoFicha;
import 'vehiculos_comun.dart';

/// La inspección de un vehículo en el chat (app 0.9.18, 4 nov 2026), como la pinta la web (`renderizarTarjetaCheckinVehiculo` de
/// `chat/index.blade.php`, la ficha `checkin_vehiculo`, `App\Vehiculos\Checkin\AvisoCheckin::ficha`). Se pinta del snapshot, que
/// es la foto de ese momento. Las fotos son rutas relativas al sitio. No confundirla con `checkin_diario`: ese es otro módulo.
class TarjetaCheckinVehiculo extends StatelessWidget {
  const TarjetaCheckinVehiculo({super.key, required this.ficha, required this.c, required this.comentar});

  final FichaAccion ficha;
  final ContextoFicha c;
  final Widget comentar;

  @override
  Widget build(BuildContext context) {
    final s = ficha.snapshot;
    final evento = txt(s, 'evento');
    final eliminada = evento == 'eliminada';
    final fotos = aListaDeMapas(s['fotos']);
    final alertas = aListaDeMapas(s['alertas']);
    final reparaciones = s['reparaciones'] is List ? [for (final x in s['reparaciones'] as List) aTexto(x)] : const <String>[];
    final totalAlertas = aInt(s['alertas_total']) > 0 ? aInt(s['alertas_total']) : alertas.length;
    final totalFotos = aInt(s['fotos_total']) > 0 ? aInt(s['fotos_total']) : fotos.length;
    final totalRep = aInt(s['reparaciones_total']) > 0 ? aInt(s['reparaciones_total']) : reparaciones.length;
    final color = colorDeHex(txt(s, 'color'), const Color(0xFF15803D));
    final id = ficha.entidadId > 0 ? ficha.entidadId : aInt(s['checkin_id']);
    final comentario = txt(s, 'comentario');
    final cuando = '${txt(s, 'fecha')}${txt(s, 'hora').isEmpty ? '' : ', ${txt(s, 'hora')}'}';
    final paso = eliminada
        ? (tono: tonoRojo, titulo: '🗑️ Inspección eliminada')
        : (aBool(s['firmada']) ? (tono: tonoVerde, titulo: '✅ Firmada por el chofer') : (tono: tonoAmbar, titulo: '⏳ Falta la firma del chofer'));
    void ver(int i) => verImagenes(
          context,
          [for (final f in fotos) NetworkImage(urlDelSitio(txt(f, 'foto')))],
          inicial: i,
          titulo: 'Checkin de vehículo',
          titulos: [for (final f in fotos) txt(f, 'p')],
        );
    return CajaFicha(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CabeceraFicha(
            icono: '🚚',
            titulo: 'Checkin de vehículo',
            color: const Color(0xFF1E3A8A),
            sello: Sello('${aInt(s['pct'])} % · ${txt(s, 'estado')}', Tono(const Color(0xFFF8FAFC), color, const Color(0xFFE2E8F0))),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                Text(txt(s, 'vehiculo').isEmpty ? 'Vehículo' : txt(s, 'vehiculo'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, height: 1.2, letterSpacing: -0.2, color: pal.tinta)),
                if (txt(s, 'placa').isNotEmpty) PlacaVehiculo(txt(s, 'placa')),
              ],
            ),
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
          RecuadroFicha(tono: paso.tono, titulo: paso.titulo, texto: ''),
          if (totalAlertas > 0) _PorRevisar(alertas: alertas, total: totalAlertas),
          if (totalRep > 0) _Taller(reparaciones: reparaciones, total: totalRep),
          if (comentario.isNotEmpty)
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
                  Padding(padding: const EdgeInsets.only(top: 3), child: Text(comentario, style: TextStyle(fontSize: 13, height: 1.4, color: pal.tinta))),
                ],
              ),
            ),
          DatosDeFicha([
            if (txt(s, 'codigo').isNotEmpty) ('Código', txt(s, 'codigo')),
            if (aInt(s['km']) > 0) ('Kilometraje', '${conMiles(aInt(s['km']))} km'),
            if (txt(s, 'por').isNotEmpty) ('Inspeccionado por', txt(s, 'por')),
            if (txt(s, 'responsable').isNotEmpty) ('Chofer', txt(s, 'responsable')),
            if (txt(s, 'fecha').isNotEmpty) ('Fecha', cuando),
            ('Puntaje', '${aInt(s['total'])} de ${aInt(s['maximo'])}'),
            if (totalFotos > 0) ('Fotos', '$totalFotos ${totalFotos == 1 ? 'foto' : 'fotos'}'),
          ]),
          if (!eliminada)
            BotonFicha(
              key: const ValueKey('ficha_ver_inspeccion'),
              texto: 'Ver la inspección',
              claro: true,
              alTocar: id <= 0 ? null : () => Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => InspeccionVehiculoPantalla(api: c.api, id: id))),
            ),
          comentar,
        ],
      ),
    );
  }
}

/// Lo que salió mal: la nota, o un «No».
class _PorRevisar extends StatelessWidget {
  const _PorRevisar({required this.alertas, required this.total});

  final List<Map<String, dynamic>> alertas;
  final int total;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
        decoration: BoxDecoration(
          color: pal.claro(const Color(0xFFFEF2F2)),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: pal.claro(const Color(0xFFFECACA))),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(total == 1 ? '⚠️ Hay 1 cosa por revisar' : '⚠️ Hay $total cosas por revisar', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFF991B1B)))),
            const SizedBox(height: 6),
            for (final a in alertas)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: Text(txt(a, 'p'), style: TextStyle(fontSize: 12, color: pal.oscuro(const Color(0xFF7F1D1D))))),
                    const SizedBox(width: 10),
                    Text(aBool(a['no']) ? 'No' : '${aInt(a['puntos'])}/10', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFFB91C1C)))),
                  ],
                ),
              ),
          ],
        ),
      );
}

/// Lo que va al taller.
class _Taller extends StatelessWidget {
  const _Taller({required this.reparaciones, required this.total});

  final List<String> reparaciones;
  final int total;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
        decoration: BoxDecoration(
          color: pal.claro(const Color(0xFFF8FAFC)),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: pal.claro(const Color(0xFFE2E8F0))),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(total == 1 ? '🔧 1 reparación' : '🔧 $total reparaciones', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFF334155)))),
            for (final r in reparaciones) Padding(padding: const EdgeInsets.only(top: 3), child: Text(r, style: TextStyle(fontSize: 12, color: pal.oscuro(const Color(0xFF475569))))),
          ],
        ),
      );
}
