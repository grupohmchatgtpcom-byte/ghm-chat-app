import 'package:flutter/material.dart';

import 'apariencia.dart';

// El reloj fácil de la app (13 nov 2026, pedido del usuario): en español, el reloj de Material sale en 24 horas («17:30»)
// aunque se le pida el de 12 (`MaterialLocalizations` de `es` dice `H:mm`), y teclear la hora cuesta. Este es una hoja
// con todo a un toque: la hora elegida en grande, a. m. / p. m., las horas del 1 al 12 y los minutos de 5 en 5. Devuelve
// un `TimeOfDay` de 24 horas, como el de Material: quien lo usa no cambia lo que manda.

Color get _tinta => pal.oscuro(const Color(0xFF0F172A));
Color get _tinta2 => pal.oscuro(const Color(0xFF334155));
Color get _gris => pal.oscuro(const Color(0xFF475569));
Color get _linea => pal.claro(const Color(0xFFE2E8F0));
Color get _hueco => pal.claro(const Color(0xFFF8FAFC));
Color get _boton => pal.nocturno ? pal.tinta : const Color(0xFF0F172A);
Color get _sobreBoton => pal.nocturno ? pal.fondo : Colors.white;
const _tabular = [FontFeature.tabularFigures()];

/// «5:30 p. m.», «12:00 a. m.».
String horaDoce(TimeOfDay t) {
  final h = t.hourOfPeriod == 0 ? 12 : t.hourOfPeriod;
  return '$h:${t.minute.toString().padLeft(2, '0')} ${t.period == DayPeriod.am ? 'a. m.' : 'p. m.'}';
}

/// Abre el reloj fácil. Null si se cierra sin «Listo».
Future<TimeOfDay?> elegirHora(BuildContext context, {required TimeOfDay inicial, String titulo = 'Hora'}) {
  FocusScope.of(context).unfocus();
  return showModalBottomSheet<TimeOfDay>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: pal.tarjeta,
    constraints: const BoxConstraints(maxWidth: 560),
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => HojaHora(inicial: inicial, titulo: titulo),
  );
}

class HojaHora extends StatefulWidget {
  const HojaHora({super.key, required this.inicial, required this.titulo});

  final TimeOfDay inicial;
  final String titulo;

  @override
  State<HojaHora> createState() => _HojaHoraState();
}

class _HojaHoraState extends State<HojaHora> {
  /// 1 a 12.
  late int _hora = widget.inicial.hourOfPeriod == 0 ? 12 : widget.inicial.hourOfPeriod;

  /// Tal cual llegó (una hora de 5:33 se respeta hasta que se toque un minuto).
  late int _minuto = widget.inicial.minute;
  late bool _pm = widget.inicial.period == DayPeriod.pm;

  TimeOfDay get _elegida => TimeOfDay(hour: (_hora % 12) + (_pm ? 12 : 0), minute: _minuto);

  @override
  Widget build(BuildContext context) {
    final abajo = MediaQuery.paddingOf(context).bottom;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.92),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    header: true,
                    child: Text(widget.titulo, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: _gris)),
                  ),
                  const SizedBox(height: 2),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      horaDoce(_elegida),
                      key: const ValueKey('hora_previa'),
                      style: TextStyle(fontSize: 40, height: 1.1, fontWeight: FontWeight.w800, letterSpacing: -1, color: _tinta, fontFeatures: _tabular),
                    ),
                  ),
                  const SizedBox(height: 14),
                  // a. m. / p. m.: lo primero que se mira, a lo ancho.
                  Row(
                    children: [
                      Expanded(child: _Toque(key: const ValueKey('hora_am'), texto: 'a. m.', pie: 'mañana', elegido: !_pm, alto: 58, alTocar: () => setState(() => _pm = false))),
                      const SizedBox(width: 8),
                      Expanded(child: _Toque(key: const ValueKey('hora_pm'), texto: 'p. m.', pie: 'tarde y noche', elegido: _pm, alto: 58, alTocar: () => setState(() => _pm = true))),
                    ],
                  ),
                  const SizedBox(height: 18),
                  _Rotulo('Hora'),
                  _Rejilla(
                    valores: const [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12],
                    texto: (v) => '$v',
                    elegido: (v) => v == _hora,
                    clave: (v) => 'hora_h_$v',
                    alTocar: (v) => setState(() => _hora = v),
                  ),
                  const SizedBox(height: 16),
                  _Rotulo('Minutos'),
                  _Rejilla(
                    valores: const [0, 5, 10, 15, 20, 25, 30, 35, 40, 45, 50, 55],
                    texto: (v) => ':${v.toString().padLeft(2, '0')}',
                    elegido: (v) => v == _minuto,
                    clave: (v) => 'hora_m_$v',
                    alTocar: (v) => setState(() => _minuto = v),
                  ),
                ],
              ),
            ),
          ),
          Container(
            padding: EdgeInsets.fromLTRB(16, 10, 16, 12 + abajo),
            decoration: BoxDecoration(color: pal.tarjeta, border: Border(top: BorderSide(color: _linea))),
            child: FilledButton(
              key: const ValueKey('hora_listo'),
              onPressed: () => Navigator.of(context).pop(_elegida),
              style: FilledButton.styleFrom(
                backgroundColor: _boton,
                foregroundColor: _sobreBoton,
                minimumSize: const Size.fromHeight(52),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                // Con la familia: un `textStyle` sin ella deja el botón con la letra del sistema, no la Inter de la app.
                textStyle: const TextStyle(fontFamily: 'Inter', fontSize: 16, fontWeight: FontWeight.w800, fontFeatures: _tabular),
              ),
              child: Text('Listo · ${horaDoce(_elegida)}'),
            ),
          ),
        ],
      ),
    );
  }
}

class _Rotulo extends StatelessWidget {
  const _Rotulo(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(texto, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: _tinta2)),
    );
  }
}

/// Doce valores en dos filas de seis: en un teléfono de 360 cada botón queda de más de 48 de ancho.
class _Rejilla extends StatelessWidget {
  const _Rejilla({required this.valores, required this.texto, required this.elegido, required this.clave, required this.alTocar});

  final List<int> valores;
  final String Function(int) texto;
  final bool Function(int) elegido;
  final String Function(int) clave;
  final ValueChanged<int> alTocar;

  @override
  Widget build(BuildContext context) {
    Widget fila(List<int> vs) => Row(
          children: [
            for (var i = 0; i < vs.length; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(child: _Toque(key: ValueKey(clave(vs[i])), texto: texto(vs[i]), elegido: elegido(vs[i]), alto: 50, alTocar: () => alTocar(vs[i]))),
            ],
          ],
        );
    return Column(
      children: [
        fila(valores.sublist(0, 6)),
        const SizedBox(height: 6),
        fila(valores.sublist(6)),
      ],
    );
  }
}

class _Toque extends StatelessWidget {
  const _Toque({super.key, required this.texto, required this.elegido, required this.alto, required this.alTocar, this.pie});

  final String texto;
  final String? pie;
  final bool elegido;
  final double alto;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: elegido,
      child: Material(
        color: elegido ? _boton : _hueco,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: elegido ? BorderSide.none : BorderSide(color: _linea, width: 1.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: alTocar,
          child: SizedBox(
            height: alto,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(texto,
                      maxLines: 1,
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: elegido ? _sobreBoton : _tinta, fontFeatures: _tabular)),
                  if (pie != null)
                    Text(pie!, maxLines: 1, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: elegido ? _sobreBoton.withAlpha(0xCC) : _gris)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
