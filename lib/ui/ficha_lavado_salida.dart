import 'package:flutter/material.dart';

import '../modelos/fichas.dart';
import '../modelos/mensaje.dart';
import '../modelos/util.dart';
import 'apariencia.dart';
import 'cuatro_fotos.dart' show diaCortoDe, nombrePropioDe;
import 'ficha_comun.dart';
import 'vistas_del_carro.dart';

// Las fichas de «Lavado de carro» y «Marcar salida» (18 nov 2026), como las pinta la web (`renderizarTarjetaLavado` y
// `renderizarTarjetaSalida` de `chat/index.blade.php`). Todo viene en el snapshot (`Lavado::publicar`, `Salida::publicar`),
// con las fotos como rutas relativas al sitio, así que se pintan sin pedir nada. Salen en el chat donde se usó la
// herramienta, no por las Reglas: no llevan comentarios. Tampoco «Ver ficha completa», como el check-in diario:
// `ajax/ficha_info` solo sirve trámites y daría 404 (o, con el mismo número, otro documento).

/// El sello «✅ Lavado» (el cian de la web: #ecfeff, #0e7490, #a5f3fc).
const _tonoLavado = Tono(Color(0xFFECFEFF), Color(0xFF0E7490), Color(0xFFA5F3FC));

/// El carro en grande con su placa en la pastilla (`.dvc-veh` y `.dvc-placa` de la web).
class _Carro extends StatelessWidget {
  const _Carro({required this.vehiculo, required this.placa});

  final String vehiculo;
  final String placa;

  static const _azul = Color(0xFF1E3A8A);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 4),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 4,
        children: [
          Text(vehiculo.isEmpty ? 'Vehículo' : vehiculo, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, height: 1.2, letterSpacing: -0.2, color: pal.tinta)),
          if (placa.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: pal.claro(const Color(0xFFEFF6FF)),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: pal.claro(const Color(0xFFBFDBFE))),
              ),
              child: Text(placa, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.7, color: pal.oscuro(_azul), fontFeatures: const [FontFeature.tabularFigures()])),
            ),
        ],
      ),
    );
  }
}

/// La observación, con su título (`.dvc-obs` de la web).
class _Observacion extends StatelessWidget {
  const _Observacion(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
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
          Padding(padding: const EdgeInsets.only(top: 3), child: Text(texto, style: TextStyle(fontSize: 13, height: 1.4, color: pal.tinta))),
        ],
      ),
    );
  }
}

/// Quién, cuándo y las fotos, en dos columnas con su raya arriba (`.dvc-datos` de la web).
class _Datos extends StatelessWidget {
  const _Datos(this.datos);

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
          for (final (etiqueta, valor) in datos)
            FilaDatoFicha(
              etiqueta: etiqueta,
              valorTexto: valor,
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

/// «sábado 31 oct, 9:44 am»: de `fecha` (Y-m-d) y `hora`.
String _cuando(String fecha, String hora) {
  final dia = diaCortoDe(fecha);
  if (hora.isEmpty) return dia;
  return dia.isEmpty ? hora : '$dia, $hora';
}

/// El lavado de un carro (`renderizarTarjetaLavado` de la web):
/// - la cabecera 🧽 «Lavado de carro» con el sello «✅ Lavado»;
/// - el carro con su placa;
/// - la tabla «Antes | Después», una fila por vista (frente, los dos lados, atrás), que abre el visor con las 8;
/// - «✅ Quedó lavado» con el día del próximo lavado;
/// - la observación, y quién lo lavó (quién lo empezó y quién lo terminó, si fueron dos), cuándo, cuánto tardó y las fotos.
class TarjetaLavado extends StatelessWidget {
  const TarjetaLavado({super.key, required this.ficha});

  final FichaAccion ficha;

  static const _celeste = Color(0xFF075985);

  /// «45 min», «1 h 20 min».
  static String tardo(int minutos) {
    final m = minutos < 0 ? 0 : minutos;
    if (m < 60) return '$m min';
    return '${m ~/ 60} h${m % 60 > 0 ? ' ${m % 60} min' : ''}';
  }

  @override
  Widget build(BuildContext context) {
    final s = ficha.snapshot;
    final vistas = vistasDelCarro(s['fotos']);
    final fotos = vistas.fold(0, (t, v) => t + (v.antes.isNotEmpty ? 1 : 0) + (v.despues.isNotEmpty ? 1 : 0));
    final proximo = diaCortoDe(txt(s, 'proximo'));
    final cada = aInt(s['cada']) > 0 ? aInt(s['cada']) : 10;
    final por = nombrePropioDe(txt(s, 'por'));
    final empezo = nombrePropioDe(txt(s, 'empezo'));
    final cuando = _cuando(txt(s, 'fecha'), txt(s, 'hora'));
    final inicioHora = txt(s, 'inicio_hora');
    final inicioFecha = txt(s, 'inicio_fecha');
    final otroDia = inicioFecha.isNotEmpty && inicioFecha != txt(s, 'fecha');
    final observacion = txt(s, 'observacion');
    final verde = pal.oscuro(const Color(0xFF166534));
    return CajaFicha(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CabeceraFicha(icono: '🧽', titulo: 'Lavado de carro', color: _celeste, sello: Sello('✅ Lavado', _tonoLavado)),
          _Carro(vehiculo: txt(s, 'vehiculo'), placa: txt(s, 'placa')),
          if (vistas.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8, bottom: 2), child: TablaAntesDespues(vistas: vistas, titulo: 'Lavado', prefijo: 'lavado')),
          // Quedó lavado y cuándo le toca otra vez.
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(top: 10),
            padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
            decoration: BoxDecoration(
              color: pal.claro(const Color(0xFFF0FDF4)),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: pal.claro(const Color(0xFFBBF7D0))),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('✅ Quedó lavado', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: verde)),
                if (proximo.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text('El próximo lavado le toca el $proximo (cada $cada días).', style: TextStyle(fontSize: 12, height: 1.35, color: verde)),
                  ),
              ],
            ),
          ),
          if (observacion.isNotEmpty) _Observacion(observacion),
          _Datos([
            if (por.isNotEmpty) ('Lavado por', empezo.isNotEmpty ? '$empezo lo empezó · $por lo terminó' : por),
            if (cuando.isNotEmpty) ('Terminado', cuando),
            if (inicioHora.isNotEmpty) ('Tardó', '${tardo(aInt(s['minutos']))} · empezó ${otroDia ? '${diaCortoDe(inicioFecha)}, ' : 'a las '}$inicioHora'),
            if (fotos > 0) ('Fotos', '$fotos ${fotos == 1 ? 'foto' : 'fotos'} · toca una para verla en grande'),
          ]),
        ],
      ),
    );
  }
}

/// La salida de un carro (`renderizarTarjetaSalida` de la web):
/// - la cabecera 🚗 «Salida de vehículo» con la hora en el sello;
/// - el carro con su placa;
/// - a dónde va («Va a» y el destino), en grande;
/// - las 4 fotos en una cuadrícula de 2×2 con el nombre de cada vista, que abre el visor;
/// - la observación, y quién la marcó, cuándo salió y las fotos.
class TarjetaSalida extends StatelessWidget {
  const TarjetaSalida({super.key, required this.ficha});

  final FichaAccion ficha;

  static const _azul = Color(0xFF1E3A8A);

  @override
  Widget build(BuildContext context) {
    final s = ficha.snapshot;
    final vistas = vistasDelCarro(s['fotos']);
    final fotos = vistas.where((v) => v.foto.isNotEmpty).length;
    final hora = txt(s, 'hora');
    final destino = txt(s, 'destino');
    final por = nombrePropioDe(txt(s, 'por'));
    final cuando = _cuando(txt(s, 'fecha'), hora);
    final observacion = txt(s, 'observacion');
    return CajaFicha(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CabeceraFicha(icono: '🚗', titulo: 'Salida de vehículo', color: _azul, sello: Sello(hora.isEmpty ? 'Salió' : hora, tonoAzulClaro)),
          _Carro(vehiculo: txt(s, 'vehiculo'), placa: txt(s, 'placa')),
          // A dónde va: el dato de la salida (`.svc-rumbo` de la web).
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(top: 8, bottom: 2),
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 9),
            decoration: BoxDecoration(
              color: pal.claro(const Color(0xFFEFF6FF)),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: pal.claro(const Color(0xFFBFDBFE))),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('VA A', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 0.7, color: pal.oscuro(const Color(0xFF1D4ED8)))),
                Text(destino.isEmpty ? '—' : destino, style: TextStyle(fontSize: 17, height: 1.25, fontWeight: FontWeight.w800, color: pal.tinta)),
              ],
            ),
          ),
          if (fotos > 0) Padding(padding: const EdgeInsets.only(top: 10, bottom: 4), child: CuadriculaDeVistas(vistas: vistas, titulo: 'Salida', prefijo: 'salida')),
          if (observacion.isNotEmpty) _Observacion(observacion),
          _Datos([
            if (por.isNotEmpty) ('Marcada por', por),
            if (cuando.isNotEmpty) ('Salió', cuando),
            if (fotos > 0) ('Fotos', '$fotos ${fotos == 1 ? 'foto' : 'fotos'} · toca una para verla en grande'),
          ]),
        ],
      ),
    );
  }
}
