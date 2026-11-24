import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart' show ImageSource;

import '../api/api.dart';
import '../api/ritmo.dart';
import '../modelos/fichas.dart';
import '../modelos/mensaje.dart' show FichaAccion, formatoMonto;
import '../modelos/util.dart';
import '../pantallas/visor_imagenes.dart' show verImagenes;
import 'apariencia.dart';
import 'camara.dart' show pedirFoto;
import 'ficha_cambio_negociacion.dart' show colorDeHex, fechaHoraNeg, sinAcentosNeg;
import 'ficha_comun.dart';
import 'ficha_tarjetas.dart' show ContextoFicha;

// Carga y descarga de combustible (Vehículos, 24 nov 2026):
// piezas compartidas por las fichas del chat (`TarjetaCombustible`) y por las dos herramientas del ⊞
// (`pantallas/carga_combustible.dart` y `pantallas/descarga_combustible.dart`): franja de saldo vivo por depósito,
// visor de soportes, línea de 3 pasos (Solicitar → Operaciones verifica → Dirección aprueba), hoja de acción y caché
// por lotes contra `/api/chat/v1/{carga-combustible|descarga-combustible}/estados`.

const rutaCargaCombustible = '/carga-combustible';
const rutaDescargaCombustible = '/descarga-combustible';

/// Ruta base de API según el tipo de ficha/solicitud.
String rutaApiCombustible(String tipo) => tipo == 'descarga_combustible' ? rutaDescargaCombustible : rutaCargaCombustible;

/// Clave dinámica del origen «depósito propio» (en producción es `'deposito'`, también acepta `'deposito_propio'`).
String claveOrigenDeposito(Map<String, dynamic> origenes) {
  if (origenes.containsKey('deposito')) return 'deposito';
  if (origenes.containsKey('deposito_propio')) return 'deposito_propio';
  return 'deposito';
}

/// Si una clave de origen representa un depósito propio que descuenta inventario.
bool esOrigenDeposito(String clave) => clave == 'deposito' || clave == 'deposito_propio';

/// Formato legible de litros con 2 decimales (`120,50`).
String litrosComb(dynamic v) => formatoMonto(aNum(v));

/// Formato legible de gasto o costo con su moneda (`$ 25,00 USD` o `1.250,00 Bs`).
String montoComb(dynamic v, String moneda) {
  final numStr = formatoMonto(aNum(v));
  return moneda.trim().toUpperCase() == 'VES' ? '$numStr Bs' : '\$ $numStr USD';
}

/// Convierte un texto con coma o punto decimal a `double`, o null si no es numérico válido.
double? parseDecimalComb(String raw) {
  final t = raw.trim().replaceAll(',', '.');
  if (t.isEmpty) return null;
  return double.tryParse(t);
}

/// Nombre legible de gasolina/diésel a partir de un mapa opcional de etiquetas del servidor.
String etiquetaTipoCombustible(String clave, [Map<String, dynamic>? tipos]) {
  final deSrv = tipos == null ? '' : aTexto(tipos[clave]).trim();
  if (deSrv.isNotEmpty) return deSrv;
  return clave == 'diesel' ? 'Diésel' : 'Gasolina';
}

Color get _tinta => pal.tinta;
Color get _texto => pal.oscuro(const Color(0xFF334155));
Color get _suave => pal.oscuro(const Color(0xFF556274));
Color get _linea => pal.claro(const Color(0xFFE2E8F0));
Color get _fondoSuave => pal.claro(const Color(0xFFF8FAFC));
Color get _azul => pal.oscuro(const Color(0xFF1D4ED8));
Color get _azulT => pal.claro(const Color(0xFFDBEAFE));
Color get _ambar => pal.oscuro(const Color(0xFF92400E));
Color get _ambarT => pal.claro(const Color(0xFFFEF3C7));
Color get _verde => pal.oscuro(const Color(0xFF15803D));
Color get _verdeT => pal.claro(const Color(0xFFDCFCE7));
Color get _rojo => pal.oscuro(const Color(0xFFB91C1C));
Color get _rojoT => pal.claro(const Color(0xFFFEE2E2));

const _cifras = [FontFeature.tabularFigures()];

// ── Estado en vivo por lotes ──

/// Caché compartida en memoria del estado vivo de fichas de Carga y Descarga de combustible.
class EstadosCombustible {
  EstadosCombustible._();

  static final _frescos = <String, Map<int, ({DateTime cuando, Map<String, dynamic> e})>>{
    'carga_combustible': {},
    'descarga_combustible': {},
  };
  static final _pedidos = <String, Set<int>>{
    'carga_combustible': {},
    'descarga_combustible': {},
  };
  static final _avisar = StreamController<void>.broadcast();
  static Timer? _espera;
  static Api? _api;
  static String? _ultimoToken;

  /// Emite un evento cada vez que se actualiza algún estado cacheado.
  static Stream<void> get cambios => _avisar.stream;

  /// Lee el estado cacheado más reciente de una solicitud, o null si aún no llegó.
  static Map<String, dynamic>? de(String tipo, int id) => _frescos[tipo]?[id]?.e;

  /// Guarda de inmediato un estado devuelto por una acción y notifica a tarjetas/listas abiertas.
  static void poner(String tipo, int id, Map<String, dynamic> e) {
    if (id <= 0) return;
    (_frescos[tipo] ??= {})[id] = (cuando: DateTime.now(), e: e);
    _avisar.add(null);
  }

  /// Agenda la consulta en lote de [id] si no existe cacheado fresco (< 20 s).
  static void pedir(Api api, String tipo, int id, {bool forzar = false}) {
    if (id <= 0) return;
    if (_ultimoToken != api.token) {
      _ultimoToken = api.token;
      for (final m in _frescos.values) {
        m.clear();
      }
      for (final s in _pedidos.values) {
        s.clear();
      }
    }
    final f = _frescos[tipo]?[id];
    if (!forzar && f != null && DateTime.now().difference(f.cuando) < const Duration(seconds: 20)) return;
    _api = api;
    (_pedidos[tipo] ??= {}).add(id);
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 350), _refrescar);
  }

  static Future<void> _refrescar() async {
    final api = _api;
    if (api == null) return;
    for (final tipo in ['carga_combustible', 'descarga_combustible']) {
      final cola = _pedidos[tipo];
      if (cola == null || cola.isEmpty) continue;
      final ids = cola.take(60).toList();
      cola.removeAll(ids);
      try {
        final r = exigirExito(await api.get('${rutaApiCombustible(tipo)}/estados', query: {'ids': ids.join(',')}));
        final estados = aMapa(r['estados']);
        final ahora = DateTime.now();
        final cache = _frescos[tipo] ??= {};
        for (final id in ids) {
          final e = estados['$id'];
          if (e is Map<String, dynamic>) cache[id] = (cuando: ahora, e: e);
        }
        _avisar.add(null);
      } on ApiError {
        // Sin red la tarjeta conserva el snapshot con que llegó.
      }
    }
  }

  /// Limpia caché y cancela temporizadores pendientes (útil en pruebas unitarias/widget).
  static void olvidar() {
    _espera?.cancel();
    _espera = null;
    _api = null;
    _ultimoToken = null;
    for (final m in _frescos.values) {
      m.clear();
    }
    for (final s in _pedidos.values) {
      s.clear();
    }
  }
}

// ── Piezas visuales compartidas ──

/// Franja superior con el saldo vivo en litros (Gasolina y Diésel) de los depósitos propios.
class FranjaDepositosCombustible extends StatelessWidget {
  const FranjaDepositosCombustible({super.key, required this.depositos});

  final List<Map<String, dynamic>> depositos;

  @override
  Widget build(BuildContext context) {
    if (depositos.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(color: _fondoSuave, border: Border(bottom: BorderSide(color: _linea))),
        child: Text('Sin depósitos propios activos', style: TextStyle(fontSize: 12.5, color: _suave)),
      );
    }
    return Container(
      key: const ValueKey('comb_franja_depositos'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      decoration: BoxDecoration(color: _fondoSuave, border: Border(bottom: BorderSide(color: _linea))),
      child: depositos.length == 1
          ? _TarjetaSaldoDeposito(deposito: depositos.first, expandir: true)
          : SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var i = 0; i < depositos.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 215, maxWidth: 280),
                      child: _TarjetaSaldoDeposito(deposito: depositos[i], expandir: false),
                    ),
                  ],
                ],
              ),
            ),
    );
  }
}

class _TarjetaSaldoDeposito extends StatelessWidget {
  const _TarjetaSaldoDeposito({required this.deposito, required this.expandir});

  final Map<String, dynamic> deposito;
  final bool expandir;

  @override
  Widget build(BuildContext context) {
    final saldos = aMapa(deposito['saldos']);
    final gas = aNumONulo(deposito['saldo_gasolina']) ?? aNum(saldos['gasolina']);
    final die = aNumONulo(deposito['saldo_diesel']) ?? aNum(saldos['diesel']);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: pal.tarjeta,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _linea),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            aTexto(deposito['nombre']).isEmpty ? 'Depósito propio' : aTexto(deposito['nombre']),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: _tinta),
          ),
          const SizedBox(height: 5),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              _PillSaldo(etiqueta: 'Gasolina', litros: gas, textoColor: _ambar, fondoColor: _ambarT),
              _PillSaldo(etiqueta: 'Diésel', litros: die, textoColor: _azul, fondoColor: _azulT),
            ],
          ),
        ],
      ),
    );
  }
}

class _PillSaldo extends StatelessWidget {
  const _PillSaldo({required this.etiqueta, required this.litros, required this.textoColor, required this.fondoColor});

  final String etiqueta;
  final double litros;
  final Color textoColor;
  final Color fondoColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: fondoColor, borderRadius: BorderRadius.circular(999)),
      child: Text(
        '$etiqueta: ${litrosComb(litros)} L',
        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: textoColor, fontFeatures: _cifras),
      ),
    );
  }
}

/// Chip del estado actual usando `estado_label`, `estado_color` y `estado_fondo`.
class EstadoCombustibleChip extends StatelessWidget {
  const EstadoCombustibleChip(this.datos, {super.key});

  final Map<String, dynamic> datos;

  @override
  Widget build(BuildContext context) {
    final label = aTexto(datos['estado_label']).trim();
    if (label.isEmpty) return const SizedBox.shrink();
    final fondo = pal.claro(colorDeHex(aTexto(datos['estado_fondo']), const Color(0xFFFEF3C7)));
    final letra = pal.oscuro(colorDeHex(aTexto(datos['estado_color']), const Color(0xFF92400E)));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(999)),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: letra),
      ),
    );
  }
}

/// Línea de tiempo de los 3 pasos (Solicitar → Operaciones verifica → Dirección aprueba).
class PasosCombustible extends StatelessWidget {
  const PasosCombustible(this.pasos, {super.key, this.completo = false});

  final List<Map<String, dynamic>> pasos;
  final bool completo;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < pasos.length; i++) _paso(pasos[i], ultimo: i == pasos.length - 1),
      ],
    );
  }

  Widget _paso(Map<String, dynamic> p, {required bool ultimo}) {
    final hecho = aBool(p['hecho']);
    final mal = aBool(p['mal']);
    final quien = aTexto(p['quien']).trim();
    final cuando = aTexto(p['cuando']).trim();
    final nota = aTexto(p['nota']).trim();
    final clave = aTexto(p['clave']).trim();
    final verNota = hecho && nota.isNotEmpty && (completo || clave != 'solicitada');
    final meta = [
      if (hecho && quien.isNotEmpty) (completo ? quien : quien.split(' ').first),
      if (hecho && cuando.isNotEmpty) fechaHoraNeg(cuando),
    ].join(' · ');

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 18,
            child: Column(
              children: [
                Container(
                  width: 18,
                  height: 18,
                  margin: const EdgeInsets.only(top: 1),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: hecho ? (mal ? _rojo : _tinta) : pal.tarjeta,
                    border: hecho ? null : Border.all(color: pal.claro(const Color(0xFFCFD7E3)), width: 2),
                  ),
                  child: hecho ? Icon(mal ? Icons.close_rounded : Icons.check_rounded, size: 12, color: pal.tarjeta) : null,
                ),
                if (!ultimo) Expanded(child: Container(width: 2, color: _linea)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: ultimo ? 0 : 9),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    aTexto(p['t']),
                    style: TextStyle(fontSize: 12.5, fontWeight: hecho ? FontWeight.w700 : FontWeight.w600, color: hecho ? _tinta : _suave),
                  ),
                  if (meta.isNotEmpty) Text(meta, style: TextStyle(fontSize: 11.5, color: _suave)),
                  if (verNota)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text('«$nota»', style: TextStyle(fontSize: 12, color: _texto, height: 1.35)),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Tira de miniaturas (`[{label, ruta}]`) que abren el visor a pantalla completa.
class GaleriaFotosCombustible extends StatelessWidget {
  const GaleriaFotosCombustible(this.fotos, {super.key});

  final List<Map<String, dynamic>> fotos;

  @override
  Widget build(BuildContext context) {
    final validas = fotos.where((f) => aTexto(f['ruta']).trim().isNotEmpty).toList();
    if (validas.isEmpty) return const SizedBox.shrink();
    final imgs = [for (final f in validas) NetworkImage(urlDelSitio(aTexto(f['ruta'])))];
    final titulos = [for (final f in validas) aTexto(f['label']).trim()];
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (var i = 0; i < validas.length; i++)
            InkWell(
              key: ValueKey('comb_foto_$i'),
              borderRadius: BorderRadius.circular(10),
              onTap: () => verImagenes(context, imgs, inicial: i, titulos: titulos),
              child: Container(
                width: 98,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: _fondoSuave,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _linea),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FotoDeRed(urlDelSitio(aTexto(validas[i]['ruta'])), alto: 68, ancho: 98),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                      child: Text(
                        titulos[i].isEmpty ? 'Soporte' : titulos[i],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: _texto),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Botones de Verificar / Aprobar / Rechazar con ancho completo para no cortar etiquetas en burbujas ni 1.3x.
class BotonesAccionCombustible extends StatelessWidget {
  const BotonesAccionCombustible({
    super.key,
    required this.solicitudId,
    required this.acciones,
    required this.alTocar,
  });

  final int solicitudId;
  final List<Map<String, dynamic>> acciones;
  final void Function(Map<String, dynamic> accion) alTocar;

  @override
  Widget build(BuildContext context) {
    if (acciones.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < acciones.length; i++) ...[
            if (i > 0) const SizedBox(height: 6),
            _boton(acciones[i]),
          ],
        ],
      ),
    );
  }

  Widget _boton(Map<String, dynamic> a) {
    final clave = aTexto(a['clave']).trim();
    final estilo = aTexto(a['estilo']).trim();
    final etiqueta = aTexto(a['etiqueta']).trim();
    final esRechazo = estilo == 'peligro' || clave == 'rechazar';
    final esVerde = estilo == 'verde' || clave == 'aprobar';
    final Color fondo = esRechazo ? _rojoT : (esVerde ? const Color(0xFF15803D) : const Color(0xFF1D4ED8));
    final Color letra = esRechazo ? _rojo : Colors.white;
    final IconData icono = esRechazo ? Icons.close_rounded : Icons.check_rounded;

    return FilledButton.icon(
      key: ValueKey('comb_accion_${solicitudId}_$clave'),
      onPressed: () => alTocar(a),
      icon: Icon(icono, size: 17),
      label: Text(etiqueta, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
      style: FilledButton.styleFrom(
        backgroundColor: fondo,
        foregroundColor: letra,
        elevation: 0,
        minimumSize: const Size(double.infinity, 42),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }
}

/// Abre la hoja inferior para Verificar (Operaciones), Aprobar (Dirección) o Rechazar (motivo >= 3 letras).
Future<Map<String, dynamic>?> pedirAccionCombustible(
  BuildContext context, {
  required Api api,
  required String tipo,
  required int id,
  required String numero,
  required Map<String, dynamic> accion,
}) {
  return showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: pal.tarjeta,
    builder: (_) => _HojaAccionCombustible(api: api, tipo: tipo, id: id, numero: numero, accion: accion),
  );
}

class _HojaAccionCombustible extends StatefulWidget {
  const _HojaAccionCombustible({
    required this.api,
    required this.tipo,
    required this.id,
    required this.numero,
    required this.accion,
  });

  final Api api;
  final String tipo;
  final int id;
  final String numero;
  final Map<String, dynamic> accion;

  @override
  State<_HojaAccionCombustible> createState() => _HojaAccionCombustibleState();
}

class _HojaAccionCombustibleState extends State<_HojaAccionCombustible> {
  final _txt = TextEditingController();
  bool _enviando = false;
  String? _error;

  String get _clave => aTexto(widget.accion['clave']).trim();
  bool get _obligatoria => aBool(widget.accion['obligatoria']) || _clave == 'rechazar';
  bool get _peligro => aTexto(widget.accion['estilo']).trim() == 'peligro' || _clave == 'rechazar';
  bool get _esVerde => aTexto(widget.accion['estilo']).trim() == 'verde' || _clave == 'aprobar';

  @override
  void dispose() {
    _txt.dispose();
    super.dispose();
  }

  Future<void> _confirmar() async {
    if (_enviando) return;
    final texto = _txt.text.trim();
    if (_obligatoria && texto.length < 3) {
      setState(() => _error = 'Escribe el motivo (al menos 3 letras).');
      return;
    }
    setState(() {
      _enviando = true;
      _error = null;
    });
    try {
      final body = _clave == 'rechazar' ? {'motivo': texto} : {'observacion': texto};
      final r = exigirExito(await widget.api.post('${rutaApiCombustible(widget.tipo)}/${widget.id}/$_clave', body));
      if (!mounted) return;
      final est = aMapa(r['estado']);
      if (est.isNotEmpty) {
        EstadosCombustible.poner(widget.tipo, widget.id, est);
      }
      HapticFeedback.lightImpact();
      Navigator.of(context).pop(r);
    } on ApiError catch (e) {
      if (!mounted) return;
      HapticFeedback.mediumImpact();
      setState(() {
        _enviando = false;
        _error = e.sinRed ? 'Sin conexión: no salió. Inténtalo otra vez.' : e.mensaje;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final etiqueta = aTexto(widget.accion['etiqueta']).trim();
    final ayuda = aTexto(widget.accion['ayuda']).trim();
    final pregunta = aTexto(widget.accion['pregunta']).trim();
    final labelCampo = pregunta.isNotEmpty ? pregunta : (_obligatoria ? 'Motivo del rechazo' : 'Observación (opcional)');
    final textoCorto = _obligatoria && _txt.text.trim().length < 3;
    final colorOk = _peligro ? const Color(0xFFB91C1C) : (_esVerde ? const Color(0xFF15803D) : const Color(0xFF1D4ED8));

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.82),
      child: Padding(
        padding: EdgeInsets.fromLTRB(18, 0, 18, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '$etiqueta · ${widget.numero}',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: _tinta),
              ),
              const SizedBox(height: 10),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_error != null)
                        Container(
                          key: const ValueKey('comb_hoja_error'),
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                          decoration: BoxDecoration(color: _rojoT, borderRadius: BorderRadius.circular(10)),
                          child: Text(_error!, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: _rojo)),
                        ),
                      if (ayuda.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Text(ayuda, style: TextStyle(fontSize: 13.5, height: 1.35, color: _texto)),
                        ),
                      Text(labelCampo, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: _tinta)),
                      const SizedBox(height: 6),
                      TextField(
                        key: const ValueKey('comb_hoja_texto'),
                        controller: _txt,
                        minLines: 2,
                        maxLines: 4,
                        maxLength: 1000,
                        textCapitalization: TextCapitalization.sentences,
                        onChanged: (_) => setState(() => _error = null),
                        decoration: InputDecoration(
                          hintText: _obligatoria ? 'Mínimo 3 caracteres' : 'Si quieres, deja una nota',
                          counterText: '',
                          filled: true,
                          fillColor: pal.tarjeta,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: _linea, width: 1.5)),
                          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: _linea, width: 1.5)),
                          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: _azul, width: 2)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _enviando ? null : () => Navigator.of(context).pop(),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        side: BorderSide(color: _linea),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      child: Text('Cancelar', style: TextStyle(fontWeight: FontWeight.w700, color: _tinta)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Opacity(
                      opacity: textoCorto ? 0.55 : 1,
                      child: FilledButton(
                        key: const ValueKey('comb_hoja_confirmar'),
                        onPressed: _enviando ? null : _confirmar,
                        style: FilledButton.styleFrom(
                          backgroundColor: colorOk,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(0, 48),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: Text(_enviando ? 'Enviando…' : etiqueta, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Contenido reutilizable de una solicitud de Carga o Descarga de combustible.
class CuerpoSolicitudCombustible extends StatelessWidget {
  const CuerpoSolicitudCombustible({
    super.key,
    required this.tipo,
    required this.id,
    required this.datos,
    required this.acciones,
    this.alTocarAccion,
    this.completo = false,
  });

  final String tipo;
  final int id;
  final Map<String, dynamic> datos;
  final List<Map<String, dynamic>> acciones;
  final void Function(Map<String, dynamic> accion)? alTocarAccion;
  final bool completo;

  @override
  Widget build(BuildContext context) {
    final esDescarga = tipo == 'descarga_combustible';
    final numero = aTexto(datos['numero']).trim().isNotEmpty
        ? aTexto(datos['numero']).trim()
        : (esDescarga ? 'Descarga #$id' : 'Carga #$id');
    final litros = aNum(datos['litros']);
    final tipoComb = aTexto(datos['tipo_combustible']).trim();
    final tipoCombLabel = aTexto(datos['tipo_combustible_label']).trim().isNotEmpty
        ? aTexto(datos['tipo_combustible_label']).trim()
        : etiquetaTipoCombustible(tipoComb);
    final esDiesel = tipoComb == 'diesel';
    final obs = aTexto(datos['observacion']).trim();
    final solNombre = aTexto(aMapa(datos['solicitante'])['nombre']).trim();
    final fotos = aListaDeMapas(datos['fotos']);
    final pasos = aListaDeMapas(datos['pasos']);
    final monto = esDescarga ? aNumONulo(datos['monto_gastado']) : aNumONulo(datos['monto_total']);
    final moneda = aTexto(datos['moneda']).trim().isEmpty ? 'USD' : aTexto(datos['moneda']).trim();
    final saldoAntes = aNumONulo(datos['saldo_antes']);
    final saldoDespues = aNumONulo(datos['saldo_despues']);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CabeceraFicha(
          icono: esDescarga ? '🛢️' : '⛽',
          titulo: numero,
          color: esDescarga ? const Color(0xFF0F766E) : const Color(0xFF1D4ED8),
          sello: EstadoCombustibleChip(datos),
          envolver: true,
        ),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '${esDescarga ? '' : '+'}${litrosComb(litros)} L',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: _tinta, fontFeatures: _cifras),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: esDiesel ? _azulT : _ambarT,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                tipoCombLabel,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: esDiesel ? _azul : _ambar),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (esDescarga) ...[
          _FilaDatoComb('Origen', aTexto(datos['origen_label']).isEmpty ? '—' : aTexto(datos['origen_label'])),
          _FilaDatoComb('Destino', aTexto(datos['destino_label']).isEmpty ? '—' : aTexto(datos['destino_label'])),
          if (monto != null && monto > 0) _FilaDatoComb('Gasto', montoComb(monto, moneda)),
        ] else ...[
          _FilaDatoComb('Depósito', aTexto(datos['deposito']).isEmpty ? '—' : aTexto(datos['deposito'])),
          _FilaDatoComb('Proveedor / Origen', aTexto(datos['origen_proveedor']).isEmpty ? '—' : aTexto(datos['origen_proveedor'])),
          if (monto != null && monto > 0) _FilaDatoComb('Costo', montoComb(monto, moneda)),
        ],
        if (saldoAntes != null && saldoDespues != null)
          Container(
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(color: _verdeT, borderRadius: BorderRadius.circular(8)),
            child: Text(
              'Saldo depósito: ${litrosComb(saldoAntes)} L → ${litrosComb(saldoDespues)} L',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: _verde, fontFeatures: _cifras),
            ),
          ),
        if (obs.isNotEmpty)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            decoration: BoxDecoration(color: _fondoSuave, borderRadius: BorderRadius.circular(9)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('«$obs»', style: TextStyle(fontSize: 13, height: 1.35, color: _texto)),
                if (solNombre.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(solNombre, style: TextStyle(fontSize: 11.5, color: _suave)),
                  ),
              ],
            ),
          ),
        if (fotos.isNotEmpty) GaleriaFotosCombustible(fotos),
        if (pasos.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: PasosCombustible(pasos, completo: completo),
          ),
        if (acciones.isNotEmpty && alTocarAccion != null)
          BotonesAccionCombustible(solicitudId: id, acciones: acciones, alTocar: alTocarAccion!),
      ],
    );
  }
}

class _FilaDatoComb extends StatelessWidget {
  const _FilaDatoComb(this.etiqueta, this.valor);

  final String etiqueta;
  final String valor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 118,
            child: Text(etiqueta, style: TextStyle(fontSize: 12.5, color: _suave)),
          ),
          Expanded(
            child: Text(
              valor,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: _tinta),
            ),
          ),
        ],
      ),
    );
  }
}

/// Ficha interactiva de Carga o Descarga de combustible dentro de una burbuja del chat.
class TarjetaCombustible extends StatefulWidget {
  const TarjetaCombustible({super.key, required this.ficha, required this.c, this.comentar});

  final FichaAccion ficha;
  final ContextoFicha c;
  final Widget? comentar;

  @override
  State<TarjetaCombustible> createState() => _TarjetaCombustibleState();
}

class _TarjetaCombustibleState extends State<TarjetaCombustible> {
  StreamSubscription<void>? _escucha;
  Timer? _cada;

  String get _tipo {
    final s = widget.ficha.snapshot;
    final esDesc = widget.ficha.entidadTipo == 'descarga_combustible' ||
        widget.ficha.clave == 'descarga_combustible' ||
        aTexto(s['formato']) == 'descarga_combustible';
    return esDesc ? 'descarga_combustible' : 'carga_combustible';
  }

  int get _id => widget.ficha.entidadId > 0 ? widget.ficha.entidadId : aInt(widget.ficha.snapshot['id']);

  @override
  void initState() {
    super.initState();
    _escucha = EstadosCombustible.cambios.listen((_) {
      if (mounted) setState(() {});
    });
    if (_id > 0) {
      EstadosCombustible.pedir(widget.c.api, _tipo, _id);
      _cada = Timer.periodic(const Duration(minutes: 2), (_) {
        if (Ritmo.instancia.puedePedir) EstadosCombustible.pedir(widget.c.api, _tipo, _id);
      });
    }
  }

  @override
  void didUpdateWidget(TarjetaCombustible oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_id > 0) EstadosCombustible.pedir(widget.c.api, _tipo, _id);
  }

  @override
  void dispose() {
    _escucha?.cancel();
    _cada?.cancel();
    super.dispose();
  }

  Future<void> _ejecutar(Map<String, dynamic> accion, String numero) async {
    final r = await pedirAccionCombustible(
      context,
      api: widget.c.api,
      tipo: _tipo,
      id: _id,
      numero: numero,
      accion: accion,
    );
    if (r == null || !mounted) return;
    avisoCorto(context, aTexto(r['msg']).isEmpty ? 'Listo.' : aTexto(r['msg']));
    widget.c.alCambiar?.call();
  }

  @override
  Widget build(BuildContext context) {
    final id = _id;
    final tipo = _tipo;
    final vivo = id > 0 ? EstadosCombustible.de(tipo, id) : null;
    if (vivo != null && vivo['existe'] == false) {
      return CajaFicha(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CabeceraFicha(
              icono: tipo == 'descarga_combustible' ? '🛢️' : '⛽',
              titulo: tipo == 'descarga_combustible' ? 'Descarga #$id' : 'Carga #$id',
              color: const Color(0xFF475569),
            ),
            Text('Ya no puedes ver esta solicitud.', style: TextStyle(fontSize: 13, color: _suave)),
          ],
        ),
      );
    }

    final datos = <String, dynamic>{...widget.ficha.snapshot, if (vivo != null) ...vivo};
    final acciones = vivo == null ? const <Map<String, dynamic>>[] : aListaDeMapas(vivo['acciones']);
    final numero = aTexto(datos['numero']).trim().isNotEmpty
        ? aTexto(datos['numero']).trim()
        : (tipo == 'descarga_combustible' ? 'Descarga #$id' : 'Carga #$id');

    return CajaFicha(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CuerpoSolicitudCombustible(
            tipo: tipo,
            id: id,
            datos: datos,
            acciones: widget.c.enHilo ? const [] : acciones,
            alTocarAccion: (a) => _ejecutar(a, numero),
          ),
          if (widget.comentar != null) widget.comentar!,
        ],
      ),
    );
  }
}

/// Lista de la pestaña «Solicitudes» compartida por Carga y Descarga de combustible.
class ListaSolicitudesCombustible extends StatelessWidget {
  const ListaSolicitudesCombustible({
    super.key,
    required this.api,
    required this.tipo,
    required this.pendientes,
    required this.alRefrescar,
    required this.alActualizarEstado,
  });

  final Api api;
  final String tipo;
  final List<Map<String, dynamic>> pendientes;
  final Future<void> Function() alRefrescar;
  final void Function(Map<String, dynamic> estado, String msg) alActualizarEstado;

  @override
  Widget build(BuildContext context) {
    if (pendientes.isEmpty) {
      return RefreshIndicator(
        onRefresh: alRefrescar,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(24),
          children: [
            const SizedBox(height: 36),
            Icon(Icons.local_gas_station_outlined, size: 44, color: _suave),
            const SizedBox(height: 10),
            Text('Sin solicitudes pendientes', textAlign: TextAlign.center, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: _tinta)),
            const SizedBox(height: 4),
            Text(
              'Las solicitudes aparecerán aquí para verificarlas, aprobarlas o revisar su estado.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13.5, color: _suave),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: alRefrescar,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
        itemCount: pendientes.length,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (context, i) {
          final item = pendientes[i];
          final id = aInt(item['id']);
          final numero = aTexto(item['numero']).trim().isNotEmpty
              ? aTexto(item['numero']).trim()
              : (tipo == 'descarga_combustible' ? 'Descarga #$id' : 'Carga #$id');
          final acciones = aListaDeMapas(item['acciones']);
          return CajaFicha(
            child: CuerpoSolicitudCombustible(
              tipo: tipo,
              id: id,
              datos: item,
              acciones: acciones,
              completo: true,
              alTocarAccion: (accion) async {
                final r = await pedirAccionCombustible(context, api: api, tipo: tipo, id: id, numero: numero, accion: accion);
                if (r == null) return;
                alActualizarEstado(aMapa(r['estado']), aTexto(r['msg']).isEmpty ? 'Listo.' : aTexto(r['msg']));
              },
            ),
          );
        },
      ),
    );
  }
}

/// Ranura reutilizable para tomar (cámara de la app) o elegir de galería una fotografía de soporte.
class SelectorFotoCombustible extends StatelessWidget {
  const SelectorFotoCombustible({
    super.key,
    required this.titulo,
    this.obligatoria = false,
    this.conError = false,
    required this.archivo,
    required this.alCambiar,
  });

  final String titulo;
  final bool obligatoria;
  final bool conError;
  final File? archivo;
  final void Function(File? nuevo) alCambiar;

  Future<void> _tomar(BuildContext context, ImageSource fuente) async {
    final xf = await pedirFoto(context, fuente);
    if (xf == null) return;
    alCambiar(File(xf.path));
  }

  @override
  Widget build(BuildContext context) {
    final f = archivo;
    final borde = conError ? _rojo : (f != null ? const Color(0xFF15803D) : _linea);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: pal.tarjeta,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: f == null
                ? () => _tomar(context, ImageSource.camera)
                : () => verImagenes(context, [FileImage(f)], titulos: [titulo]),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: borde, width: conError || f != null ? 1.5 : 1),
              ),
              child: f == null
                  ? Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(color: _azulT, borderRadius: BorderRadius.circular(10)),
                          child: Icon(Icons.photo_camera_outlined, color: _azul, size: 22),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(titulo, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: _tinta)),
                              Text(
                                obligatoria ? 'Obligatoria · toca para usar la cámara' : 'Opcional · toca para usar la cámara',
                                style: TextStyle(fontSize: 12, color: conError ? _rojo : _suave),
                              ),
                            ],
                          ),
                        ),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.file(
                            f,
                            height: 110,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => Container(
                              height: 110,
                              color: _fondoSuave,
                              alignment: Alignment.center,
                              child: Icon(Icons.image_outlined, color: _suave),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            Text(titulo, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _tinta)),
                            Wrap(
                              spacing: 4,
                              children: [
                                TextButton(
                                  onPressed: () => _tomar(context, ImageSource.camera),
                                  style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                                  child: const Text('Repetir'),
                                ),
                                TextButton(
                                  onPressed: () => alCambiar(null),
                                  style: TextButton.styleFrom(foregroundColor: _rojo, visualDensity: VisualDensity.compact),
                                  child: const Text('Quitar'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
            ),
          ),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => _tomar(context, ImageSource.gallery),
            icon: Icon(Icons.photo_library_outlined, size: 16, color: _azul),
            label: Text(
              f == null ? 'Elegir de galería' : 'Cambiar desde galería',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: _azul),
            ),
            style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2)),
          ),
        ),
      ],
    );
  }
}

/// Prepara un archivo de imagen para `Api.enviarConArchivos` conservando su extensión y MIME reales.
({String campo, File archivo, String nombre, String? tipo}) adjuntoFotoCombustible(String campo, File archivo, String prefijo) {
  final ext = archivo.path.split('.').last.toLowerCase();
  if (ext == 'png') {
    return (campo: campo, archivo: archivo, nombre: '$prefijo.png', tipo: 'image/png');
  }
  if (ext == 'webp') {
    return (campo: campo, archivo: archivo, nombre: '$prefijo.webp', tipo: 'image/webp');
  }
  return (campo: campo, archivo: archivo, nombre: '$prefijo.jpg', tipo: 'image/jpeg');
}

/// Filtra listas locales (como vehículos) ignorando acentos y mayúsculas.
bool coincideSinAcentos(String texto, String consulta) {
  final q = sinAcentosNeg(consulta.trim());
  if (q.isEmpty) return true;
  return sinAcentosNeg(texto).contains(q);
}

/// Aviso corto que flota sobre el pie fijo cuando está visible el formulario.
void avisoCombustible(BuildContext context, String texto, {bool mal = false, bool conPie = false}) {
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(texto),
      behavior: conPie ? SnackBarBehavior.floating : SnackBarBehavior.fixed,
      margin: conPie ? const EdgeInsets.fromLTRB(14, 6, 14, 84) : null,
      backgroundColor: mal ? const Color(0xFF991B1B) : null,
    ));
}
