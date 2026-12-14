import 'package:flutter/material.dart';

import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import '../pantallas/checkin_equipos_panel.dart';
import '../pantallas/visor_imagenes.dart';
import 'apariencia.dart';
import 'checkin_equipos_comun.dart' show CaraColaborador;
import 'ficha_cambio_negociacion.dart' show colorDeHex;
import 'ficha_comun.dart';
import 'ficha_tarjetas.dart' show ContextoFicha;

/// Lo que dice el recuadro del paso, o null en una ficha sin paso: las viejas y la del hilo (`pasoCheckinEquipo` de la web).
({Tono tono, String titulo, String texto})? pasoDeAuditoria(Map<String, dynamic> s) {
  final q = txt(s, 'quien');
  return switch (txt(s, 'evento')) {
    'por_confirmar' => (tono: tonoAmbar, titulo: '⏳ Falta la confirmación de Dirección', texto: ''),
    'por_verificar' => (tono: tonoAmbar, titulo: '⏳ Falta la verificación de presidencia', texto: q.isEmpty ? '' : 'Confirmada por $q'),
    'terminada' => (tono: tonoVerde, titulo: '✅ Terminada', texto: q.isEmpty ? '' : 'Verificada por $q'),
    'eliminada' => (tono: tonoRojo, titulo: '🗑️ Auditoría eliminada', texto: ''),
    'borrador' => (tono: tonoGris, titulo: '📝 Guardada sin finalizar', texto: ''),
    _ => null,
  };
}

/// La auditoría de un equipo en el chat (app 0.9.18, 4 nov 2026), como la pinta la web (`renderizarTarjetaCheckinEquipo` de
/// `chat/index.blade.php`, la ficha `checkin_equipo`). Sale UNA POR PASO y se pinta del snapshot, que es la foto de ese
/// momento: la primera lleva las fotos y lo que hay por revisar; las de por_verificar, terminada y eliminada son cortas,
/// porque la auditoría ya está arriba. Las fotos son rutas relativas al sitio.
class TarjetaCheckinEquipo extends StatelessWidget {
  const TarjetaCheckinEquipo({super.key, required this.ficha, required this.c, required this.comentar});

  final FichaAccion ficha;
  final ContextoFicha c;
  final Widget comentar;

  @override
  Widget build(BuildContext context) {
    final s = ficha.snapshot;
    final evento = txt(s, 'evento');
    final paso = pasoDeAuditoria(s);
    final corta = const {'por_verificar', 'terminada', 'eliminada'}.contains(evento);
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
          _NombreDelEquipo(nombre: txt(s, 'equipo'), tipo: txt(s, 'tipo_nombre')),
          if (persona.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 5, bottom: 6),
              child: Row(
                children: [
                  CaraColaborador(
                    api: c.api,
                    foto: txt(s, 'colaborador_foto').isNotEmpty ? txt(s, 'colaborador_foto') : txt(s, 'cara'),
                    nombre: txt(s, 'colaborador'),
                    lado: 26,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(persona, style: TextStyle(fontSize: 13, color: pal.oscuro(const Color(0xFF475569)))),
                  ),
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
          if (paso != null) RecuadroFicha(tono: paso.tono, titulo: paso.titulo, texto: paso.texto),
          if (!corta) _Estado(alertas: alertas, total: totalAlertas),
          if (!corta && observacion.isNotEmpty)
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
          DatosDeFicha([
            if (txt(s, 'codigo').isNotEmpty) ('Código', txt(s, 'codigo')),
            if (txt(s, 'por').isNotEmpty) ('Auditado por', txt(s, 'por')),
            if (txt(s, 'fecha').isNotEmpty) ('Fecha', cuando),
            ('Puntaje', '${aInt(s['total'])} de ${aInt(s['maximo'])}'),
            if (totalFotos > 0) ('Fotos', '$totalFotos ${totalFotos == 1 ? 'foto' : 'fotos'}'),
          ]),
          if (evento != 'eliminada')
            BotonFicha(
              key: const ValueKey('ficha_ver_auditoria'),
              texto: 'Ver la auditoría',
              claro: true,
              alTocar: id <= 0 ? null : () => Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => AuditoriaEquipoPantalla(api: c.api, id: id))),
            ),
          comentar,
        ],
      ),
    );
  }
}

/// Un equipo del inventario en el chat (4 nov 2026, la ficha `equipo_checkin`, `renderizarTarjetaEquipoCheckin` de la web): lo
/// que le pasó y, al editarlo, qué se tocó. Su número es el del equipo, no el de una auditoría.
class TarjetaEquipoCheckin extends StatelessWidget {
  const TarjetaEquipoCheckin({super.key, required this.ficha, required this.c, required this.comentar});

  final FichaAccion ficha;
  final ContextoFicha c;
  final Widget comentar;

  @override
  Widget build(BuildContext context) {
    final s = ficha.snapshot;
    final evento = txt(s, 'evento');
    final titulo = switch (evento) {
      'equipo_nuevo' => 'Equipo registrado',
      'equipo_editado' => 'Equipo editado',
      'equipo_eliminado' => 'Equipo eliminado',
      _ => 'Equipo',
    };
    final id = ficha.entidadId > 0 ? ficha.entidadId : aInt(s['equipo_id']);
    final cambios = s['cambios'] is List ? [for (final x in s['cambios'] as List) aTexto(x)] : const <String>[];
    final foto = txt(s, 'foto');
    final cuando = '${txt(s, 'fecha')}${txt(s, 'hora').isEmpty ? '' : ', ${txt(s, 'hora')}'}';
    return CajaFicha(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CabeceraFicha(
            icono: '💻',
            titulo: titulo,
            color: const Color(0xFF1E3A8A),
            sello: txt(s, 'tipo_nombre').isEmpty ? null : Sello(txt(s, 'tipo_nombre'), tonoGris),
          ),
          Text(txt(s, 'equipo').isEmpty ? 'Equipo' : txt(s, 'equipo'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, height: 1.2, letterSpacing: -0.2, color: pal.tinta)),
          if (foto.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Semantics(
                button: true,
                label: 'Ver la foto de ${txt(s, 'equipo')}',
                child: GestureDetector(
                  onTap: () => verImagenes(context, [NetworkImage(urlDelSitio(foto))], titulo: txt(s, 'equipo')),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: AspectRatio(aspectRatio: 16 / 10, child: FotoDeRed(urlDelSitio(foto))),
                  ),
                ),
              ),
            ),
          if (cambios.isNotEmpty) RecuadroFicha(tono: tonoGris, titulo: 'Cambió: ${cambios.join(', ')}', texto: ''),
          DatosDeFicha([
            if (aBool(s['de_vehiculo']))
              ('Vehículo', txt(s, 'responsable').isEmpty ? 'Sin vehículo' : txt(s, 'responsable'))
            else
              ('Responsable', txt(s, 'responsable').isEmpty ? 'Sin responsable' : txt(s, 'responsable')),
            if (txt(s, 'codigo').isNotEmpty) ('Código', txt(s, 'codigo')),
            if (txt(s, 'serie').isNotEmpty) ('Serial', txt(s, 'serie')),
            if (txt(s, 'estado_texto').isNotEmpty) ('Estado', txt(s, 'estado_texto')),
            if (txt(s, 'quien').isNotEmpty) ('Por', txt(s, 'quien')),
            if (txt(s, 'fecha').isNotEmpty) ('Fecha', cuando),
          ]),
          if (evento != 'equipo_eliminado')
            BotonFicha(
              key: const ValueKey('ficha_ver_equipo'),
              texto: 'Ver el equipo',
              claro: true,
              alTocar: id <= 0 ? null : () => Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => EquipoAuditadoPantalla(api: c.api, id: id))),
            ),
          comentar,
        ],
      ),
    );
  }
}

class _NombreDelEquipo extends StatelessWidget {
  const _NombreDelEquipo({required this.nombre, required this.tipo});

  final String nombre;
  final String tipo;

  @override
  Widget build(BuildContext context) => Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 4,
        children: [
          Text(nombre.isEmpty ? 'Equipo' : nombre, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, height: 1.2, letterSpacing: -0.2, color: pal.tinta)),
          if (tipo.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: pal.claro(const Color(0xFFEFF6FF)),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: pal.claro(const Color(0xFFBFDBFE))),
              ),
              child: Text(tipo, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.3, color: pal.oscuro(const Color(0xFF1E3A8A)))),
            ),
        ],
      );
}

/// El recuadro de un paso, o de lo que cambió.
class RecuadroFicha extends StatelessWidget {
  const RecuadroFicha({super.key, required this.tono, required this.titulo, required this.texto});

  final Tono tono;
  final String titulo;
  final String texto;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
        decoration: BoxDecoration(color: tono.fondo, borderRadius: BorderRadius.circular(10), border: Border.all(color: tono.borde)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(titulo, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: tono.letra)),
            if (texto.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(texto, style: TextStyle(fontSize: 12, color: tono.letra))),
          ],
        ),
      );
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

/// Rótulo y valor, bajo una raya. Si un valor es largo se apila en bloque a todo el ancho.
class DatosDeFicha extends StatelessWidget {
  const DatosDeFicha(this.datos, {super.key});

  final List<(String, String)> datos;

  @override
  Widget build(BuildContext context) {
    final estiloEt = TextStyle(fontSize: 12, height: 1.35, fontWeight: FontWeight.w600, color: pal.oscuro(const Color(0xFF64748B)));
    final estiloVal = TextStyle(fontSize: 12, height: 1.35, fontWeight: FontWeight.w700, color: pal.tinta);
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.only(top: 4),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: pal.rayaSuave))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final d in datos)
            FilaDatoFicha(
              etiqueta: d.$1,
              valorTexto: d.$2,
              estiloEtiqueta: estiloEt,
              estiloValor: estiloVal,
              bordeSuperior: false,
              padding: const EdgeInsets.only(top: 4),
              alinearValorIzquierdaEnFila: true,
              anchoFijoEtiqueta: 84,
              limiteValor: 42,
              limiteTotal: 58,
            ),
        ],
      ),
    );
  }
}

/// Una foto de la cuadrícula, con su pregunta encima.
class FotoDeCheckin extends StatelessWidget {
  const FotoDeCheckin({super.key, required this.f, required this.i, required this.alTocar});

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
