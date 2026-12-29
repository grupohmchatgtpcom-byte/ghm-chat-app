import 'package:flutter/material.dart';

import '../modelos/util.dart';
import 'apariencia.dart';
import 'ficha_comun.dart';

// Las rutas de entrega por lo que les falta (12 nov 2026), como `chat/partials/pf_ruta_js.blade.php` (`TOCA`, `tarjetaRuta`,
// `gruposHtml`): «Aceptada · 1 entrega» no decía cuál era ni si tocaba ir a cargar o a entregar. Se agrupan por lo que falta
// —por aceptar, por cargar, por entregar— con su color, su icono y su nombre (el color nunca va solo), y cada ruta dice a
// quién va, con qué facturas y quién la asignó (`Recorrido::senas`). Los nombres son los de `Ruta::NOMBRES`.

/// Lo que le falta a una ruta según su estado: su grupo, su icono, sus colores y lo que se le dice a cada quien.
class TocaRuta {
  const TocaRuta({
    required this.icono,
    required this.nombre,
    required this.grupo,
    required this.tuyas,
    required this.suyas,
    required this.velo,
    required this.tono,
    required this.tono2,
    required this.lleno,
    required this.chip,
    required this.chipLetra,
  });

  /// El de la banda del grupo.
  final String icono;

  /// El de una ruta, como `Ruta::NOMBRES`.
  final String nombre;

  /// El del grupo y el de la ficha del chofer en la lista («Abiertas · 1»).
  final String grupo;

  /// La ayuda del grupo para quien las lleva…
  final String tuyas;

  /// …y para quien mira las de otro.
  final String suyas;

  // Los colores son los de día: de noche los fondos pasan por `pal.claro` y las letras por `pal.oscuro`.
  final Color velo;
  final Color tono;
  final Color tono2;

  /// El fondo de la cuenta del grupo, con la letra blanca: se lee igual de día y de noche.
  final Color lleno;
  final Color chip;
  final Color chipLetra;
}

const tocaDeRutas = <String, TocaRuta>{
  'cerrada': TocaRuta(
    icono: '🔔',
    nombre: 'Por aceptar',
    grupo: 'Por aceptar',
    tuyas: 'Toca una para aceptarla.',
    suyas: 'Todavía no las acepta.',
    velo: Color(0xFFFEF3C7),
    tono: Color(0xFF78350F),
    tono2: Color(0xFF92400E),
    lleno: Color(0xFFB45309),
    chip: Color(0xFFFEF3C7),
    chipLetra: Color(0xFF92400E),
  ),
  'aceptada': TocaRuta(
    icono: '📦',
    nombre: 'Por cargar',
    grupo: 'Por cargar',
    tuyas: 'Ve al almacén a recibir la mercancía.',
    suyas: 'Aceptadas: falta que reciba la mercancía.',
    velo: Color(0xFFDBEAFE),
    tono: Color(0xFF1E3A8A),
    tono2: Color(0xFF1E40AF),
    lleno: Color(0xFF1D4ED8),
    chip: Color(0xFFDBEAFE),
    chipLetra: Color(0xFF1D4ED8),
  ),
  'cargada': TocaRuta(
    icono: '⏳',
    nombre: 'Cargado · próx. salida',
    grupo: 'Cargado · próx. salida',
    tuyas: 'Ya tienes la mercancía cargada: ponlo en ruta cuando salgas.',
    suyas: 'Mercancía cargada con el chofer esperando próxima salida.',
    velo: Color(0xFFFFEDD5),
    tono: Color(0xFF7C2D12),
    tono2: Color(0xFF9A3412),
    lleno: Color(0xFFC2410C),
    chip: Color(0xFFFFEDD5),
    chipLetra: Color(0xFF9A3412),
  ),
  'en_curso': TocaRuta(
    icono: '🚚',
    nombre: 'Por entregar',
    grupo: 'Por entregar',
    tuyas: 'Ya llevas la mercancía: ve a entregar.',
    suyas: 'Ya cargó: va entregando.',
    velo: Color(0xFFDCFCE7),
    tono: Color(0xFF14532D),
    tono2: Color(0xFF166534),
    lleno: Color(0xFF15803D),
    chip: Color(0xFFDCFCE7),
    chipLetra: Color(0xFF166534),
  ),
  'abierta': TocaRuta(
    icono: '🔓',
    nombre: 'Abierta',
    grupo: 'Abiertas',
    tuyas: '',
    suyas: 'Aún admiten pedidos: no le han llegado.',
    velo: Color(0xFFEDE9FE),
    tono: Color(0xFF4C1D95),
    tono2: Color(0xFF5B21B6),
    lleno: Color(0xFF6D28D9),
    chip: Color(0xFFEDE9FE),
    chipLetra: Color(0xFF6D28D9),
  ),
  'terminada': TocaRuta(
    icono: '',
    nombre: 'Terminada',
    grupo: 'Terminadas',
    tuyas: '',
    suyas: '',
    velo: Color(0xFFF1F5F9),
    tono: Color(0xFF334155),
    tono2: Color(0xFF475569),
    lleno: Color(0xFF475569),
    chip: Color(0xFFF1F5F9),
    chipLetra: Color(0xFF475569),
  ),
};

/// Los grupos en el orden en que le tocan a quien la lleva. Las terminadas van aparte, en gris.
const ordenDeRutas = ['cerrada', 'aceptada', 'cargada', 'en_curso', 'abierta'];

/// Un estado que no se conoce se trata como una ruta por aceptar, como la web.
TocaRuta tocaDe(String estado) => tocaDeRutas[estado] ?? tocaDeRutas['cerrada']!;

/// «1 entrega», «3 entregas».
String pluralDe(int n, String uno, String varios) => '$n ${n == 1 ? uno : varios}';

/// Los textos de una lista del servidor, sin vacíos.
List<String> textosDe(dynamic v) => v is List ? v.map((x) => aTexto(x).trim()).where((x) => x.isNotEmpty).toList() : const [];

/// «126801, 126802, 126803 y 2 más».
String listaCorta(List<String> l, int tope) => l.take(tope).join(', ') + (l.length > tope ? ' y ${l.length - tope} más' : '');

/// ¿Trae las señas? Un servidor de antes del 12 nov 2026 no: su tarjeta sale como en la 0.9.36, y sin «Cambiar chofer».
bool conSenas(Map<String, dynamic> r) => r['clientes'] is List;

/// El nombre de su estado: el del servidor y, si no viene, el de `Ruta::NOMBRES`.
String nombreDeRuta(Map<String, dynamic> r) => txt(r, 'nombre').isEmpty ? tocaDe(txt(r, 'estado')).nombre : txt(r, 'nombre');

/// «Factura 126767», «Facturas 126801, 126802», o sus pedidos si aún no hay factura.
String documentosDeRuta(Map<String, dynamic> r) {
  final f = textosDe(r['facturas']);
  if (f.isNotEmpty) return '${f.length == 1 ? 'Factura' : 'Facturas'} ${listaCorta(f, 3)}';
  final p = textosDe(r['folios']);
  return p.isEmpty ? '' : '${p.length == 1 ? 'Pedido' : 'Pedidos'} ${listaCorta(p, 3)}';
}

/// Los clientes de una ruta, hasta [tope], y cuántos más, separados por [entre]: con comas se confundían con la coma de
/// «2021, C.A.».
String clientesDeRuta(Map<String, dynamic> r, int tope, String entre) {
  final c = textosDe(r['clientes']);
  final resto = c.length - tope;
  return [...c.take(tope), if (resto > 0) 'y ${pluralDe(resto, 'cliente', 'clientes')} más'].join(entre);
}

/// «Asignó Zoar Rollings · 12/11 09:28»: a quien el chofer le pregunta.
String asignoDeRuta(Map<String, dynamic> r) =>
    [if (txt(r, 'asigno').isNotEmpty) 'Asignó ${txt(r, 'asigno')}', txt(r, 'asignada')].where((x) => x.isNotEmpty).join(' · ');

/// Lo de la derecha de cada ruta, cuánto lleva de lo que le toca: «2 entregas», «1/3 cargados», «0/1 entregada».
(String, String) avanceDeRuta(Map<String, dynamic> r) {
  final n = aInt(r['paradas']);
  return switch (txt(r, 'estado')) {
    'aceptada' => ('${aInt(r['cargadas'])}/$n', n == 1 ? 'cargado' : 'cargados'),
    'cargada' => ('$n', n == 1 ? 'cargado' : 'cargados'),
    'en_curso' || 'terminada' => ('${aInt(r['entregadas'])}/$n', n == 1 ? 'entregada' : 'entregadas'),
    _ => ('$n', n == 1 ? 'entrega' : 'entregas'),
  };
}

/// «2 de 5 entregas · 1 sin entregar»: la cuenta de la tarjeta de antes del 12 nov 2026.
String cuentaDeRuta(Map<String, dynamic> r) {
  final paradas = aInt(r['paradas']);
  final entregas = paradas == 1 ? 'entrega' : 'entregas';
  final devueltas = aInt(r['devueltas']);
  return [
    aInt(r['hechas']) > 0 ? '${aInt(r['entregadas'])} de $paradas $entregas' : '$paradas $entregas',
    if (aInt(r['no_entregadas']) > 0) '${aInt(r['no_entregadas'])} sin entregar',
    if (devueltas > 0) '$devueltas ${devueltas == 1 ? 'devuelta' : 'devueltas'}',
  ].join(' · ');
}

/// Cuántas rutas hay de cada cosa, en el orden de los grupos: lo de un chofer en una lista, no una ficha por ruta.
List<(String, int)> cuentasDeRutas(List<Map<String, dynamic>> rutas) => [
      for (final e in ordenDeRutas)
        if (rutas.any((r) => txt(r, 'estado') == e)) (e, rutas.where((r) => txt(r, 'estado') == e).length),
    ];

/// Lo que ya lleva alguien, para elegir a quién pasarle una ruta: «2 por aceptar · 1 por cargar», o «Sin rutas activas».
String cargaDe(List<Map<String, dynamic>> rutas) {
  final partes = [
    for (final (e, n) in cuentasDeRutas(rutas)) e == 'abierta' ? pluralDe(n, 'abierta', 'abiertas') : '$n ${tocaDe(e).nombre.toLowerCase()}',
  ];
  return partes.isEmpty ? 'Sin rutas activas' : partes.join(' · ');
}

const _cifras = [FontFeature.tabularFigures()];

/// Las rutas de alguien agrupadas por lo que les falta (`gruposHtml`): cada grupo con su banda y sus tarjetas, y las
/// terminadas aparte. Un estado que no es de ningún grupo no sale, como en la web.
class GruposDeRutas extends StatelessWidget {
  const GruposDeRutas({super.key, required this.rutas, required this.tuyas, required this.alAbrir, this.alCambiar, this.salida = false});

  final List<Map<String, dynamic>> rutas;

  /// Se le habla a quien las lleva; si no, a quien las mira desde el panel.
  final bool tuyas;
  final void Function(Map<String, dynamic>) alAbrir;

  /// Quien mira arma rutas: la que aún no ha recibido mercancía se le puede pasar a otro. Null: no se ofrece.
  final void Function(Map<String, dynamic>)? alCambiar;

  /// Dice de dónde sale cada una, para quien la lleva.
  final bool salida;

  @override
  Widget build(BuildContext context) {
    final grupos = [
      for (final e in ordenDeRutas)
        if (rutas.any((r) => txt(r, 'estado') == e)) (e, rutas.where((r) => txt(r, 'estado') == e).toList()),
    ];
    final hechas = rutas.where((r) => txt(r, 'estado') == 'terminada').toList();
    final cambiar = alCambiar;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (estado, suyas) in grupos)
          Padding(
            padding: const EdgeInsets.only(bottom: 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                BandaDeRutas(estado: estado, cuantas: suyas.length, tuyas: tuyas),
                for (final r in suyas)
                  TarjetaDeRuta(ruta: r, salida: salida, alAbrir: () => alAbrir(r), alCambiar: cambiar == null ? null : () => cambiar(r)),
              ],
            ),
          ),
        if (hechas.isNotEmpty) ...[
          Padding(
            padding: EdgeInsets.fromLTRB(2, grupos.isEmpty ? 2 : 0, 2, 8),
            child: Semantics(header: true, child: Text('Terminadas', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.tinta))),
          ),
          for (final r in hechas) TarjetaDeRuta(ruta: r, alAbrir: () => alAbrir(r)),
        ],
      ],
    );
  }
}

/// La banda de un grupo: su icono, su nombre, lo que hay que hacer y cuántas son, en el color del grupo.
class BandaDeRutas extends StatelessWidget {
  const BandaDeRutas({super.key, required this.estado, required this.cuantas, required this.tuyas});

  final String estado;
  final int cuantas;
  final bool tuyas;

  @override
  Widget build(BuildContext context) {
    final t = tocaDe(estado);
    final ayuda = tuyas ? t.tuyas : t.suyas;
    return Container(
      key: ValueKey('rp_grupo_$estado'),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: pal.claro(t.velo), borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          ExcludeSemantics(child: Text(t.icono, style: const TextStyle(fontSize: 22, height: 1))),
          const SizedBox(width: 10),
          Expanded(
            child: Semantics(
              header: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t.grupo, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, height: 1.2, color: pal.oscuro(t.tono))),
                  if (ayuda.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Text(ayuda, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.3, color: pal.oscuro(t.tono2))),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 10),
          Semantics(
            label: pluralDe(cuantas, 'ruta', 'rutas'),
            child: ExcludeSemantics(
              child: Container(
                constraints: const BoxConstraints(minWidth: 30),
                height: 30,
                padding: const EdgeInsets.symmetric(horizontal: 9),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: t.lleno, borderRadius: BorderRadius.circular(15)),
                child: Text('$cuantas', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Colors.white, fontFeatures: _cifras)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Una ruta en una lista (`tarjetaRuta` de la web): a quién va, con qué facturas, quién la asignó y, a la derecha, cuánto
/// lleva de lo que le toca. Lo que salió mal (sin entregar, devuelto) va marcado. Sin las señas sale como en la 0.9.36.
class TarjetaDeRuta extends StatelessWidget {
  const TarjetaDeRuta({super.key, required this.ruta, required this.alAbrir, this.alCambiar, this.salida = false});

  final Map<String, dynamic> ruta;
  final VoidCallback alAbrir;

  /// Quien mira arma rutas: si a esta aún se le puede cambiar el chofer (`cambia_chofer`), lo ofrece al pie.
  final VoidCallback? alCambiar;

  /// Dice de dónde sale, salvo en la que ya va entregando.
  final bool salida;

  @override
  Widget build(BuildContext context) {
    final r = ruta;
    final id = aInt(r['id']);
    final senas = conSenas(r);
    final cambiar = alCambiar;
    final conBoton = cambiar != null && senas && aBool(r['cambia_chofer']);
    final primero = textosDe(r['clientes']).firstOrNull;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: pal.tarjeta,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: pal.borde)),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MergeSemantics(
              child: InkWell(
                key: ValueKey('rp_ruta_$id'),
                onTap: alAbrir,
                child: senas ? _conSenas(r) : _comoAntes(r),
              ),
            ),
            if (conBoton) ...[
              Container(height: 1, color: pal.borde),
              Material(
                color: pal.superficie,
                child: InkWell(
                  key: ValueKey('rp_cambiar_$id'),
                  onTap: cambiar,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.swap_horiz_rounded, size: 19, color: pal.azulFuerte),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'Cambiar chofer',
                              semanticsLabel: primero == null ? 'Cambiar chofer' : 'Cambiar chofer de la ruta de $primero',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: pal.azulFuerte),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String get _salida => txt(ruta, 'salida');

  Widget _conSenas(Map<String, dynamic> r) {
    final estado = txt(r, 'estado');
    final t = tocaDe(estado);
    final clientes = textosDe(r['clientes']);
    final doc = [documentosDeRuta(r), if (salida && _salida.isNotEmpty && estado != 'en_curso' && estado != 'cargada') 'sale de $_salida'].where((x) => x.isNotEmpty).join(' · ');
    final pie = estado == 'terminada' ? (txt(r, 'fecha').isEmpty ? '' : 'Terminó el ${txt(r, 'fecha')}') : asignoDeRuta(r);
    final pospuestas = aInt(r['pospuestas']);
    final sinEntregar = aInt(r['no_entregadas']);
    final devueltas = aInt(r['devueltas']);
    final (numero, que) = avanceDeRuta(r);
    final cliente = TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, height: 1.25, color: pal.tinta);
    return Semantics(
      label: '${t.nombre}:',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Uno solo puede ocupar dos líneas; si son varios, una cada uno.
                  if (clientes.isEmpty)
                    Text(pluralDe(aInt(r['paradas']), 'entrega', 'entregas'), style: cliente)
                  else
                    for (final c in clientes.take(2)) Text(c, maxLines: clientes.length > 1 ? 1 : 2, overflow: TextOverflow.ellipsis, style: cliente),
                  if (clientes.length > 2)
                    Text('y ${pluralDe(clientes.length - 2, 'cliente', 'clientes')} más', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, height: 1.3, color: pal.tinta)),
                  if (doc.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(doc, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, height: 1.3, color: pal.tinta2)),
                    ),
                  if (pie.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(pie, style: TextStyle(fontSize: 12.5, height: 1.35, color: pal.gris)),
                    ),
                  if (pospuestas > 0 || sinEntregar > 0 || devueltas > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          if (pospuestas > 0) Pastilla('🔒 $pospuestas próx. salida', fondo: const Color(0xFFFFEDD5), letra: const Color(0xFF9A3412)),
                          if (sinEntregar > 0) Pastilla('$sinEntregar sin entregar', fondo: const Color(0xFFFEF3C7), letra: const Color(0xFF92400E)),
                          if (devueltas > 0) Pastilla('↩ ${pluralDe(devueltas, 'devuelta', 'devueltas')}', fondo: const Color(0xFFFEE2E2), letra: const Color(0xFF991B1B)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Container(
              constraints: const BoxConstraints(minWidth: 62),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
              decoration: BoxDecoration(color: pal.claro(t.velo), borderRadius: BorderRadius.circular(12)),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(numero, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, height: 1.1, color: pal.oscuro(t.tono), fontFeatures: _cifras)),
                  const SizedBox(height: 2),
                  Text(que, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, height: 1.1, color: pal.oscuro(t.tono2))),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// La de la 0.9.36: su nombre (o la fecha, si terminó) y su cuenta.
  Widget _comoAntes(Map<String, dynamic> r) {
    final estado = txt(r, 'estado');
    final hecha = estado == 'terminada';
    final cuenta = [cuentaDeRuta(r), if (salida && _salida.isNotEmpty && estado != 'en_curso') 'sale de $_salida'].join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(hecha && txt(r, 'fecha').isNotEmpty ? txt(r, 'fecha') : nombreDeRuta(r), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: pal.tinta)),
                Text(cuenta, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: pal.gris)),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: pal.gris),
        ],
      ),
    );
  }
}

/// En la lista de choferes, una ficha por estado con su cuenta («Por aceptar · 2»), no una por ruta.
class FichasDeRutas extends StatelessWidget {
  const FichasDeRutas({super.key, required this.rutas});

  final List<Map<String, dynamic>> rutas;

  @override
  Widget build(BuildContext context) {
    final cuentas = cuentasDeRutas(rutas);
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      children: cuentas.isEmpty
          ? [const Pastilla('Sin ruta activa', fondo: Color(0xFFF1F5F9), letra: Color(0xFF475569))]
          : [
              for (final (e, n) in cuentas) Pastilla('${tocaDe(e).grupo} · $n', fondo: tocaDe(e).chip, letra: tocaDe(e).chipLetra),
            ],
    );
  }
}

/// El sello del estado de una ruta (el detalle de una ruta ajena, la hoja de cambiar el chofer).
class SelloDeRuta extends StatelessWidget {
  const SelloDeRuta({super.key, required this.ruta});

  final Map<String, dynamic> ruta;

  @override
  Widget build(BuildContext context) {
    final t = tocaDe(txt(ruta, 'estado'));
    return Pastilla(nombreDeRuta(ruta), fondo: t.chip, letra: t.chipLetra, grande: true);
  }
}

const motivosSacarDeRuta = <String>[
  'Solicitado por Verificación / Almacén',
  'Producto o cantidad no coincide',
  'Cambio de ruta o chofer',
  'Otro motivo',
];

/// Hoja modal estilo Apple HIG para sacar una parada de una ruta activa y devolverla a Verificación › Por asignar.
Future<String?> pedirMotivoDevolverVerificacion(
  BuildContext context, {
  required String folio,
  String chofer = '',
  String rutaNombre = '',
  bool esTraslado = false,
}) async {
  var elegido = motivosSacarDeRuta.first;
  final otroCtrl = TextEditingController();
  String? errorOtro;

  final resultado = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: pal.tarjeta,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setModal) {
        final esOtro = elegido == motivosSacarDeRuta.last;
        final sub = [
          if (folio.isNotEmpty) folio,
          if (rutaNombre.isNotEmpty) rutaNombre,
          if (chofer.isNotEmpty) 'Chofer: $chofer',
        ].join(' · ');
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 16 + MediaQuery.viewInsetsOf(ctx).bottom),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '↩ Devolver a verificación',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: pal.tinta),
                  ),
                  if (sub.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(sub, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: pal.gris)),
                    ),
                  Container(
                    margin: const EdgeInsets.only(top: 10, bottom: 10),
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
                      color: pal.claro(const Color(0xFFFFFBEB)),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: pal.claro(const Color(0xFFFDE68A))),
                    ),
                    child: Text(
                      esTraslado
                          ? 'Se sacará la transferencia de la ruta, se avisará al chofer y volverá a Verificación › Por asignar.'
                          : 'Se sacará el pedido de la ruta, se avisará al chofer y volverá a Verificación › Por asignar.',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, height: 1.35, color: pal.oscuro(const Color(0xFF92400E))),
                    ),
                  ),
                  for (final m in motivosSacarDeRuta)
                    InkWell(
                      key: ValueKey('motivo_sacar_$m'),
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => setModal(() {
                        elegido = m;
                        errorOtro = null;
                      }),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                        child: Row(
                          children: [
                            Icon(
                              elegido == m ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
                              color: elegido == m ? pal.azulPrimario : pal.gris2,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                m,
                                style: TextStyle(
                                  fontSize: 14.5,
                                  fontWeight: elegido == m ? FontWeight.w700 : FontWeight.w500,
                                  color: pal.tinta,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (esOtro)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: TextField(
                        key: const ValueKey('motivo_sacar_otro'),
                        controller: otroCtrl,
                        autofocus: true,
                        minLines: 2,
                        maxLines: 4,
                        maxLength: 300,
                        textCapitalization: TextCapitalization.sentences,
                        onChanged: (_) {
                          if (errorOtro != null) setModal(() => errorOtro = null);
                        },
                        decoration: InputDecoration(
                          hintText: 'Escribe el motivo de la devolución…',
                          errorText: errorOtro,
                          filled: true,
                          fillColor: pal.superficie,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      TextButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        style: TextButton.styleFrom(minimumSize: const Size(88, 46)),
                        child: const Text('Cancelar'),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton(
                          key: const ValueKey('confirmar_sacar_verif'),
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFFB91C1C),
                            foregroundColor: Colors.white,
                            minimumSize: const Size.fromHeight(48),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          onPressed: () {
                            final motivoFinal = esOtro ? otroCtrl.text.trim() : elegido;
                            if (motivoFinal.isEmpty) {
                              setModal(() => errorOtro = 'Escribe el motivo.');
                              return;
                            }
                            Navigator.of(ctx).pop(motivoFinal);
                          },
                          child: const Text('↩ Devolver a verificación', style: TextStyle(fontWeight: FontWeight.w800)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
  WidgetsBinding.instance.addPostFrameCallback((_) => otroCtrl.dispose());
  return resultado;
}
