import 'package:flutter/material.dart';

import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../pantallas/checkin_equipos_panel.dart';
import '../pantallas/visor_imagenes.dart';
import 'apariencia.dart';
import 'ficha_cambio_negociacion.dart' show colorDeHex;
import 'ficha_comun.dart';
import 'ficha_tarjetas.dart' show ContextoFicha;

/// La auditoría de un equipo en el chat (app 0.9.18, 4 nov 2026), como la pinta la web (`renderizarTarjetaCheckinEquipo` de
/// `chat/index.blade.php`, la ficha `checkin_equipo`). Se pinta del snapshot: es la foto de ese momento, y el paso del
/// proceso se ve al abrirla. Las fotos son rutas relativas al sitio; «Ver la auditoría» abre su pantalla de Mi panel.
class TarjetaCheckinEquipo extends StatelessWidget {
  const TarjetaCheckinEquipo({super.key, required this.ficha, required this.c});

  final FichaAccion ficha;
  final ContextoFicha c;

  @override
  Widget build(BuildContext context) {
    final s = ficha.snapshot;
    final fotos = aListaDeMapas(s['fotos']);
    final alertas = aListaDeMapas(s['alertas']);
    final totalAlertas = aInt(s['alertas_total']) > 0 ? aInt(s['alertas_total']) : alertas.length;
    final totalFotos = aInt(s['fotos_total']) > 0 ? aInt(s['fotos_total']) : fotos.length;
    final color = colorDeHex(txt(s, 'color'), const Color(0xFF15803D));
    final id = aInt(s['auditoria_id']) > 0 ? aInt(s['auditoria_id']) : ficha.entidadId;
    final observacion = txt(s, 'observacion');
    final cargo = txt(s, 'cargo');
    final persona = '${txt(s, 'colaborador')}${cargo.isEmpty ? '' : ' · $cargo'}';
    final cuando = '${txt(s, 'fecha')}${txt(s, 'hora').isEmpty ? '' : ', ${txt(s, 'hora')}'}';
    void ver(int i) => verImagenes(
          context,
          [for (final f in fotos) NetworkImage(urlDelSitio(txt(f, 'foto')))],
          inicial: i,
          titulo: 'Checkin de equipo',
          titulos: [for (final f in fotos) txt(f, 'p')],
        );
    return CajaFicha(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CabeceraFicha(
            icono: '💻',
            titulo: 'Checkin de equipo',
            color: const Color(0xFF1E3A8A),
            sello: Sello('${aInt(s['pct'])} % · ${txt(s, 'estado')}', Tono(const Color(0xFFF8FAFC), color, const Color(0xFFE2E8F0))),
          ),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(txt(s, 'equipo').isEmpty ? 'Equipo' : txt(s, 'equipo'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, height: 1.2, letterSpacing: -0.2, color: pal.tinta)),
              if (txt(s, 'tipo_nombre').isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: pal.claro(const Color(0xFFEFF6FF)),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: pal.claro(const Color(0xFFBFDBFE))),
                  ),
                  child: Text(txt(s, 'tipo_nombre'), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.3, color: pal.oscuro(const Color(0xFF1E3A8A)))),
                ),
            ],
          ),
          if (persona.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3, bottom: 6), child: Text(persona, style: TextStyle(fontSize: 13, color: pal.oscuro(const Color(0xFF475569))))),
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
                          ? SizedBox(width: ancho, height: ancho * 10 / 16, child: _Foto(f: fotos[i], i: i, alTocar: () => ver(i)))
                          : SizedBox(width: celda, height: celda, child: _Foto(f: fotos[i], i: i, alTocar: () => ver(i))),
                  ],
                );
              }),
            ),
          _Estado(alertas: alertas, total: totalAlertas),
          if (observacion.isNotEmpty)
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
                  Padding(padding: const EdgeInsets.only(top: 3), child: Text(observacion, style: TextStyle(fontSize: 13, height: 1.4, color: pal.tinta))),
                ],
              ),
            ),
          Container(
            margin: const EdgeInsets.only(top: 10),
            padding: const EdgeInsets.only(top: 4),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: pal.rayaSuave))),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (txt(s, 'por').isNotEmpty) _Dato('Auditado por', txt(s, 'por')),
                if (txt(s, 'fecha').isNotEmpty) _Dato('Fecha', cuando),
                _Dato('Puntaje', '${aInt(s['total'])} de ${aInt(s['maximo'])}'),
                if (totalFotos > 0) _Dato('Fotos', '$totalFotos ${totalFotos == 1 ? 'foto' : 'fotos'}'),
              ],
            ),
          ),
          BotonFicha(
            key: const ValueKey('ficha_ver_auditoria'),
            texto: 'Ver la auditoría',
            claro: true,
            alTocar: id <= 0
                ? null
                : () => Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => AuditoriaEquipoPantalla(api: c.api, id: id))),
          ),
        ],
      ),
    );
  }
}

/// Lo que hay por revisar, en rojo, o «Todo en orden», en verde.
class _Estado extends StatelessWidget {
  const _Estado({required this.alertas, required this.total});

  final List<Map<String, dynamic>> alertas;
  final int total;

  @override
  Widget build(BuildContext context) {
    final bien = total == 0;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
      decoration: BoxDecoration(
        color: pal.claro(bien ? const Color(0xFFF0FDF4) : const Color(0xFFFEF2F2)),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: pal.claro(bien ? const Color(0xFFBBF7D0) : const Color(0xFFFECACA))),
      ),
      child: bien
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('✅ Todo en orden', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFF166534)))),
                Padding(padding: const EdgeInsets.only(top: 2), child: Text('Ningún punto salió mal.', style: TextStyle(fontSize: 12, color: pal.oscuro(const Color(0xFF166534))))),
              ],
            )
          : Column(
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
                        Text(
                          aBool(a['prohibida']) ? 'No autorizada' : '${aInt(a['puntos'])}/10',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: pal.oscuro(const Color(0xFFB91C1C))),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

class _Dato extends StatelessWidget {
  const _Dato(this.etiqueta, this.valor);

  final String etiqueta;
  final String valor;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 84, child: Text(etiqueta, style: TextStyle(fontSize: 12, height: 1.35, fontWeight: FontWeight.w600, color: pal.oscuro(const Color(0xFF64748B))))),
            const SizedBox(width: 10),
            Expanded(child: Text(valor, style: TextStyle(fontSize: 12, height: 1.35, fontWeight: FontWeight.w700, color: pal.tinta))),
          ],
        ),
      );
}

/// Una foto de la cuadrícula, con su pregunta encima.
class _Foto extends StatelessWidget {
  const _Foto({required this.f, required this.i, required this.alTocar});

  final Map<String, dynamic> f;
  final int i;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '${txt(f, 'p')}. Ver la foto',
      child: GestureDetector(
        key: ValueKey('eqk_foto_$i'),
        onTap: alTocar,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Container(
            color: pal.claro(const Color(0xFFE2E8F0)),
            child: Stack(
              fit: StackFit.expand,
              children: [
                FotoDeRed(urlDelSitio(txt(f, 'foto'))),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(8, 22, 8, 7),
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Color(0xD10F172A), Color(0x000F172A)]),
                    ),
                    child: Text(txt(f, 'p'), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, height: 1.25, color: Colors.white)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
