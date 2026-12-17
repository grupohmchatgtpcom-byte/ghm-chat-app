import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart' show ImageSource;

import '../api/api.dart';
import '../modelos/util.dart';
import '../ui/camara.dart';
import '../ui/checkin_piezas.dart' show BotonObservacionCheckin;
import '../ui/checkin_supervisor_ui.dart';
import 'checkin_supervisor_tienda_panel.dart';
import 'visor_imagenes.dart';

/// Abre la herramienta «Checkin de Supervisor de Tienda» (Supervisión Master).
/// Devuelve el mensaje de confirmación si se guardó una visita, o null si se cerró sin guardar.
Future<String?> abrirCheckinSupervisorTienda(
  BuildContext context, {
  required Api api,
  int conv = 0,
  int locationInicial = 0,
}) {
  return Navigator.of(context).push<String>(
    MaterialPageRoute<String>(
      builder: (_) => CheckinSupervisorTiendaPantalla(
        api: api,
        conv: conv,
        locationInicial: locationInicial,
      ),
    ),
  );
}

enum _VistaSupervisor { tiendas, paso, revisar, listo }

class _RespuestaLocal {
  String estado = '';
  String observacion = '';
  bool mostrarObs = false;
  File? foto;
}

class CheckinSupervisorTiendaPantalla extends StatefulWidget {
  const CheckinSupervisorTiendaPantalla({
    super.key,
    required this.api,
    this.conv = 0,
    this.locationInicial = 0,
  });

  final Api api;
  final int conv;
  final int locationInicial;

  @override
  State<CheckinSupervisorTiendaPantalla> createState() => _CheckinSupervisorTiendaPantallaState();
}

class _CheckinSupervisorTiendaPantallaState extends State<CheckinSupervisorTiendaPantalla> {
  final _scroll = ScrollController();
  final _buscarCtrl = TextEditingController();
  final _obsCtrl = TextEditingController();
  final _obsGenCtrl = TextEditingController();

  bool _cargando = true;
  String? _errorCarga;
  bool _guardando = false;
  String? _progresoGuardado;
  String? _errorPaso;

  List<Map<String, dynamic>> _tiendas = const [];
  List<Map<String, dynamic>> _preguntas = const [];

  _VistaSupervisor _vista = _VistaSupervisor.tiendas;
  String _filtroTiendas = 'todas';
  String _busqueda = '';
  Map<String, dynamic>? _tienda;
  int _indice = 0;
  final Map<String, _RespuestaLocal> _respuestas = {};
  Map<String, dynamic>? _guardado;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    _scroll.dispose();
    _buscarCtrl.dispose();
    _obsCtrl.dispose();
    _obsGenCtrl.dispose();
    super.dispose();
  }

  Future<void> _cargar() async {
    setState(() {
      _cargando = true;
      _errorCarga = null;
    });
    try {
      final r = exigirExito(await widget.api.get(
        '/checkin-supervisor-tienda/inicio',
        query: widget.conv > 0 ? {'conv': '${widget.conv}'} : null,
      ));
      if (!mounted) return;
      _tiendas = aListaDeMapas(r['tiendas']);
      _preguntas = aListaDeMapas(r['preguntas']);
      if (widget.locationInicial > 0) {
        final match = _tiendas.where((t) => aInt(t['id']) == widget.locationInicial).firstOrNull;
        if (match != null && _preguntas.isNotEmpty) {
          _tienda = match;
          _vista = _VistaSupervisor.paso;
          _indice = 0;
          _sincronizarObsPaso();
        }
      }
      setState(() => _cargando = false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _errorCarga = e.toString();
      });
    }
  }

  _RespuestaLocal _resp(String clave) => _respuestas.putIfAbsent(clave, _RespuestaLocal.new);

  void _sincronizarObsPaso() {
    if (_preguntas.isEmpty || _indice < 0 || _indice >= _preguntas.length) return;
    final clave = aTexto(_preguntas[_indice]['clave']);
    final texto = _resp(clave).observacion;
    if (_obsCtrl.text != texto) {
      _obsCtrl.value = TextEditingValue(text: texto, selection: TextSelection.collapsed(offset: texto.length));
    }
  }

  void _irAPaso(int nuevo) {
    if (nuevo < 0 || nuevo >= _preguntas.length) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _indice = nuevo;
      _vista = _VistaSupervisor.paso;
      _errorPaso = null;
      _sincronizarObsPaso();
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  ({int cumple, int regular, int noCumple, int na, double pct, String resultado}) _calcularResumen() {
    var cumple = 0;
    var regular = 0;
    var noCumple = 0;
    var na = 0;
    for (final p in _preguntas) {
      if (aTexto(p['tipo']) == 'observacion') continue;
      final est = _resp(aTexto(p['clave'])).estado;
      switch (est) {
        case 'cumple':
          cumple++;
        case 'regular':
          regular++;
        case 'no_cumple':
          noCumple++;
        case 'na':
          na++;
      }
    }
    final evals = cumple + regular + noCumple;
    final pct = evals > 0 ? (((cumple * 100.0) + (regular * 50.0)) / evals) : 100.0;
    final redondeado = double.parse(pct.toStringAsFixed(1));
    return (
      cumple: cumple,
      regular: regular,
      noCumple: noCumple,
      na: na,
      pct: redondeado,
      resultado: supClasificar(redondeado),
    );
  }

  int _respondidas() {
    var n = 0;
    for (final p in _preguntas) {
      final r = _resp(aTexto(p['clave']));
      if (aTexto(p['tipo']) == 'observacion') {
        if (r.observacion.trim().isNotEmpty) n++;
      } else if (r.estado.isNotEmpty) {
        n++;
      }
    }
    return n;
  }

  void _volver() {
    if (_guardando) return;
    FocusScope.of(context).unfocus();
    switch (_vista) {
      case _VistaSupervisor.tiendas:
        Navigator.of(context).pop(null);
      case _VistaSupervisor.listo:
        Navigator.of(context).pop(aTexto(_guardado?['msg']));
      case _VistaSupervisor.paso:
        if (_indice > 0) {
          _irAPaso(_indice - 1);
        } else if (widget.locationInicial > 0) {
          Navigator.of(context).pop(null);
        } else {
          setState(() {
            _vista = _VistaSupervisor.tiendas;
            _errorPaso = null;
          });
          if (_scroll.hasClients) _scroll.jumpTo(0);
        }
      case _VistaSupervisor.revisar:
        _irAPaso(math.max(0, _preguntas.length - 1));
    }
  }

  void _siguientePaso() {
    if (_preguntas.isEmpty) return;
    final p = _preguntas[_indice];
    final clave = aTexto(p['clave']);
    final esObs = aTexto(p['tipo']) == 'observacion';
    final r = _resp(clave);
    if (!esObs && r.estado.isEmpty) {
      HapticFeedback.mediumImpact();
      setState(() => _errorPaso = 'Selecciona una respuesta para continuar.');
      return;
    }
    if (!esObs && r.estado == 'no_cumple' && r.observacion.trim().isEmpty) {
      HapticFeedback.mediumImpact();
      setState(() => _errorPaso = 'Escribe una breve observación del hallazgo marcado como No cumple.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => _errorPaso = null);
    if (_indice >= _preguntas.length - 1) {
      setState(() => _vista = _VistaSupervisor.revisar);
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } else {
      _irAPaso(_indice + 1);
    }
  }

  Future<void> _tomarFoto(String clave) async {
    final fuente = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      backgroundColor: SupPaleta.of(context).card,
      builder: (hoja) {
        final p = SupPaleta.of(hoja);
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  leading: Icon(Icons.photo_camera_rounded, color: p.tint),
                  title: Text('Tomar foto con la cámara', style: TextStyle(fontWeight: FontWeight.w600, color: p.label)),
                  onTap: () => Navigator.of(hoja).pop(ImageSource.camera),
                ),
                ListTile(
                  leading: Icon(Icons.photo_library_rounded, color: p.tint),
                  title: Text('Elegir de la galería', style: TextStyle(fontWeight: FontWeight.w600, color: p.label)),
                  onTap: () => Navigator.of(hoja).pop(ImageSource.gallery),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (fuente == null || !mounted) return;
    final xf = await pedirFoto(context, fuente, lado: 1400, calidad: 72);
    if (xf == null || !mounted) return;
    setState(() {
      _resp(clave).foto = File(xf.path);
    });
  }

  Future<void> _abrirHojaPuntos() async {
    final elegido = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: SupPaleta.of(context).bg,
      builder: (hoja) {
        final p = SupPaleta.of(hoja);
        return DraggableScrollableSheet(
          initialChildSize: 0.72,
          minChildSize: 0.45,
          maxChildSize: 0.92,
          expand: false,
          builder: (_, ctrl) => Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 12, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Puntos del check-in',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: p.label),
                      ),
                    ),
                    TextButton(
                      onPressed: () => Navigator.of(hoja).pop(),
                      child: Text('Cerrar', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: p.tint)),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  controller: ctrl,
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  children: [
                    SupInsetGroup(
                      children: [
                        for (var i = 0; i < _preguntas.length; i++) ...[
                          if (i > 0) const SupSeparador(sangria: 62),
                          _filaSaltoPunto(hoja, p, i),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
    if (elegido != null && mounted) {
      _irAPaso(elegido);
    }
  }

  Widget _filaSaltoPunto(BuildContext hoja, SupPaleta p, int idx) {
    final pr = _preguntas[idx];
    final clave = aTexto(pr['clave']);
    final r = _resp(clave);
    final esObs = aTexto(pr['tipo']) == 'observacion';
    String estClave = 'pend';
    String estLabel = 'Pendiente';
    if (esObs) {
      estClave = r.observacion.trim().isNotEmpty ? 'texto' : 'pend';
      estLabel = r.observacion.trim().isNotEmpty ? 'Escrito' : 'Opcional';
    } else if (r.estado.isNotEmpty) {
      estClave = r.estado;
      estLabel = switch (r.estado) {
        'cumple' => 'Cumple',
        'regular' => 'Regular',
        'no_cumple' => 'No cumple',
        'na' => 'N/A',
        _ => 'Pendiente',
      };
    }

    return InkWell(
      key: ValueKey('sup_jump_$idx'),
      onTap: () => Navigator.of(hoja).pop(idx),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: _vista == _VistaSupervisor.paso && _indice == idx ? p.tintSoft : p.fill,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '${idx + 1}',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: _vista == _VistaSupervisor.paso && _indice == idx ? p.tint : p.label,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                aTexto(pr['titulo']),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: p.label),
              ),
            ),
            const SizedBox(width: 8),
            SupPastilla(texto: estLabel, clave: estClave),
          ],
        ),
      ),
    );
  }

  Future<void> _guardar() async {
    if (_guardando || _tienda == null) return;
    for (var i = 0; i < _preguntas.length; i++) {
      final pr = _preguntas[i];
      if (aTexto(pr['tipo']) == 'observacion') continue;
      final r = _resp(aTexto(pr['clave']));
      if (r.estado.isEmpty || (r.estado == 'no_cumple' && r.observacion.trim().isEmpty)) {
        HapticFeedback.mediumImpact();
        setState(() {
          _indice = i;
          _vista = _VistaSupervisor.paso;
          _errorPaso = r.estado.isEmpty
              ? 'Falta responder este punto.'
              : 'Agrega una observación para este hallazgo.';
          _sincronizarObsPaso();
        });
        if (_scroll.hasClients) _scroll.jumpTo(0);
        return;
      }
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _guardando = true;
      _errorPaso = null;
      _progresoGuardado = null;
    });

    try {
      final conFotos = [
        for (final pr in _preguntas)
          if (_resp(aTexto(pr['clave'])).foto != null)
            (clave: aTexto(pr['clave']), foto: _resp(aTexto(pr['clave'])).foto!),
      ];

      String lote = '';
      if (conFotos.isNotEmpty) {
        final rnd = math.Random().nextInt(0x7FFFFFFF).toRadixString(36);
        lote = 'sm_${DateTime.now().millisecondsSinceEpoch}_$rnd';
        const tamLote = 5;
        for (var i = 0; i < conFotos.length; i += tamLote) {
          final bloque = conFotos.sublist(i, math.min(i + tamLote, conFotos.length));
          if (mounted) {
            setState(() => _progresoGuardado = 'Subiendo fotos (${math.min(i + bloque.length, conFotos.length)}/${conFotos.length})…');
          }
          exigirExito(await widget.api.enviarConArchivos(
            '/checkin-supervisor-tienda',
            campos: {
              'solo_fotos_lote': '1',
              'fotos_lote': lote,
            },
            archivos: [
              for (final b in bloque)
                (campo: 'foto[${b.clave}]', archivo: b.foto, nombre: '${b.clave}.jpg', tipo: 'image/jpeg'),
            ],
          ));
        }
      }

      if (mounted) {
        setState(() => _progresoGuardado = 'Guardando check-in…');
      }

      final payload = <String, dynamic>{};
      for (final pr in _preguntas) {
        final clave = aTexto(pr['clave']);
        final esObs = aTexto(pr['tipo']) == 'observacion';
        final r = _resp(clave);
        payload[clave] = {
          'clave': clave,
          'estado': esObs ? 'texto' : r.estado,
          'observacion': r.observacion.trim(),
        };
      }

      final campos = <String, String>{
        'location_id': '${aInt(_tienda!['id'])}',
        'conv': '${widget.conv}',
        'respuestas': jsonEncode(payload),
        'observaciones_generales': _obsGenCtrl.text.trim(),
        if (lote.isNotEmpty) 'fotos_lote': lote,
      };

      final res = exigirExito(await widget.api.post('/checkin-supervisor-tienda', campos));
      if (!mounted) return;
      HapticFeedback.lightImpact();
      setState(() {
        _guardando = false;
        _progresoGuardado = null;
        _guardado = res;
        _vista = _VistaSupervisor.listo;
      });
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _guardando = false;
        _progresoGuardado = null;
        _errorPaso = e.toString();
      });
      if (_scroll.hasClients) _scroll.jumpTo(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = SupPaleta.of(context);
    final mostrarProgreso = !_cargando && _errorCarga == null && (_vista == _VistaSupervisor.paso || _vista == _VistaSupervisor.revisar);
    final mostrarDock = !_cargando && _errorCarga == null && (_vista == _VistaSupervisor.paso || _vista == _VistaSupervisor.revisar);

    String navTitulo = 'Supervisión Master';
    String? navSub;
    String? textoAtras = 'Atrás';
    VoidCallback? alVolver = _volver;

    switch (_vista) {
      case _VistaSupervisor.tiendas:
        navTitulo = 'Supervisión Master';
        textoAtras = 'Atrás';
      case _VistaSupervisor.paso:
        navTitulo = aTexto(_tienda?['nombre']).isNotEmpty ? aTexto(_tienda?['nombre']) : 'Supervisión Master';
        navSub = 'Supervisión Master';
        textoAtras = _indice == 0 ? (widget.locationInicial > 0 ? 'Atrás' : 'Tiendas') : 'Anterior';
      case _VistaSupervisor.revisar:
        navTitulo = 'Resumen';
        navSub = aTexto(_tienda?['nombre']);
        textoAtras = 'Puntos';
      case _VistaSupervisor.listo:
        navTitulo = 'Check-in guardado';
        alVolver = null;
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _volver();
      },
      child: Scaffold(
        backgroundColor: p.bg,
        body: Stack(
          children: [
            Column(
              children: [
                SupGlassNavBar(
                  titulo: navTitulo,
                  subtitulo: navSub,
                  textoAtras: textoAtras,
                  alVolver: alVolver,
                  derecha: _vista == _VistaSupervisor.listo
                      ? null
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            BotonObservacionCheckin(api: widget.api, conv: widget.conv, soloIcono: true),
                            if (mostrarProgreso) ...[
                              const SizedBox(width: 6),
                              GestureDetector(
                                key: const ValueKey('sup_btn_puntos'),
                                onTap: _abrirHojaPuntos,
                                child: Container(
                                  constraints: const BoxConstraints(minHeight: 34),
                                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                                  decoration: BoxDecoration(color: p.fill, borderRadius: BorderRadius.circular(999)),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.format_list_bulleted_rounded, size: 16, color: p.label),
                                      const SizedBox(width: 4),
                                      Text(
                                        '${_respondidas()}/${_preguntas.length}',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          color: p.label,
                                          fontFeatures: const [FontFeature.tabularFigures()],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                  inferior: mostrarProgreso ? _barraProgreso(p) : null,
                ),
                Expanded(
                  child: _cargando
                      ? Center(child: CircularProgressIndicator(color: p.tint))
                      : _errorCarga != null
                          ? _vistaErrorCarga(p)
                          : _cuerpo(p, mostrarDock),
                ),
              ],
            ),
            if (mostrarDock)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: _dockInferior(p),
              ),
          ],
        ),
      ),
    );
  }

  Widget _barraProgreso(SupPaleta p) {
    return Row(
      children: [
        for (var i = 0; i < _preguntas.length; i++) ...[
          if (i > 0) const SizedBox(width: 3),
          Expanded(
            child: Builder(builder: (_) {
              final pr = _preguntas[i];
              final r = _resp(aTexto(pr['clave']));
              final esObs = aTexto(pr['tipo']) == 'observacion';
              Color color = p.fill2;
              if (esObs) {
                if (r.observacion.trim().isNotEmpty) color = p.tint;
              } else {
                color = switch (r.estado) {
                  'cumple' => p.green,
                  'regular' => p.orange,
                  'no_cumple' => p.red,
                  'na' => p.gray,
                  _ => p.fill2,
                };
              }
              final actual = _vista == _VistaSupervisor.paso && _indice == i;
              return AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                height: actual ? 6.5 : 4,
                decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(999)),
              );
            }),
          ),
        ],
      ],
    );
  }

  Widget _vistaErrorCarga(SupPaleta p) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: SupInsetGroup(
          padding: const EdgeInsets.all(20),
          children: [
            Icon(Icons.error_outline_rounded, size: 38, color: p.red),
            const SizedBox(height: 10),
            Text(
              _errorCarga ?? 'No se pudo cargar Supervisión Master.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 15, color: p.label),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _cargar,
              style: FilledButton.styleFrom(backgroundColor: p.tint, minimumSize: const Size(0, 44)),
              child: const Text('Reintentar'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _cuerpo(SupPaleta p, bool conDock) {
    final paddingInferior = conDock ? 116.0 : 32.0;
    Widget contenido = switch (_vista) {
      _VistaSupervisor.tiendas => _vistaTiendas(p),
      _VistaSupervisor.paso => _vistaPaso(p),
      _VistaSupervisor.revisar => _vistaRevisar(p),
      _VistaSupervisor.listo => _vistaListo(p),
    };

    if (_vista == _VistaSupervisor.paso) {
      contenido = GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragEnd: (d) {
          final v = d.primaryVelocity ?? 0;
          if (v.abs() < 260) return;
          if (v > 0 && _indice > 0) {
            _irAPaso(_indice - 1);
          } else if (v < 0) {
            _siguientePaso();
          }
        },
        child: contenido,
      );
    }

    return SingleChildScrollView(
      controller: _scroll,
      padding: EdgeInsets.fromLTRB(16, 12, 16, paddingInferior),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: contenido,
        ),
      ),
    );
  }

  Widget _vistaTiendas(SupPaleta p) {
    final q = _busqueda.trim().toLowerCase();
    final pendCount = _tiendas.where((t) => aInt(t['visitas_mes']) == 0).length;
    final filtradas = _tiendas.where((t) {
      if (_filtroTiendas == 'pendientes' && aInt(t['visitas_mes']) > 0) return false;
      if (q.isEmpty) return true;
      return aTexto(t['nombre']).toLowerCase().contains(q);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 2, 4, 4),
          child: Text(
            'Supervisión Master',
            style: TextStyle(fontSize: 30, fontWeight: FontWeight.w700, letterSpacing: -0.7, color: p.label),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
          child: Text(
            'Elige la tienda a evaluar · ${_preguntas.length} puntos activos',
            style: TextStyle(fontSize: 15, color: p.label2),
          ),
        ),
        SupSearchField(
          campoKey: const ValueKey('sup_buscar_tienda'),
          controlador: _buscarCtrl,
          placeholder: 'Buscar tienda',
          alCambiar: (v) => setState(() => _busqueda = v),
        ),
        const SizedBox(height: 12),
        SupSegmentedControl<String>(
          valor: _filtroTiendas,
          opciones: [
            (valor: 'todas', etiqueta: 'Todas (${_tiendas.length})'),
            (valor: 'pendientes', etiqueta: 'Pendientes este mes ($pendCount)'),
          ],
          alCambiar: (v) => setState(() => _filtroTiendas = v),
        ),
        if (filtradas.isEmpty) ...[
          const SizedBox(height: 16),
          SupInsetGroup(
            padding: const EdgeInsets.all(24),
            children: [
              Text('No hay tiendas en esta vista.', textAlign: TextAlign.center, style: TextStyle(color: p.label2, fontSize: 15)),
            ],
          ),
        ] else ...[
          const SupSectionHeader('Tiendas'),
          SupInsetGroup(
            children: [
              for (var i = 0; i < filtradas.length; i++) ...[
                if (i > 0) const SupSeparador(sangria: 68),
                _filaTienda(p, filtradas[i]),
              ],
            ],
          ),
        ],
      ],
    );
  }

  Widget _filaTienda(SupPaleta p, Map<String, dynamic> t) {
    final id = aInt(t['id']);
    final nombre = aTexto(t['nombre']);
    final ultimoPct = t['ultimo_pct'] == null ? null : aNum(t['ultimo_pct']);
    final ultimoRes = aTexto(t['ultimo_resultado']);
    final ultimaFecha = aTexto(t['ultima_fecha']);
    final visitasMes = aInt(t['visitas_mes']);
    final badge = ultimoPct != null ? '${ultimoPct.round()}%' : '—';
    final sub = ultimaFecha.isNotEmpty ? 'Última: $ultimaFecha · $visitasMes este mes' : 'Sin visitas este mes';
    final c = ultimoRes.isNotEmpty ? supColoresPill(p, ultimoRes) : (bg: p.fill, fg: p.label2);

    return InkWell(
      key: ValueKey('sup_tienda_$id'),
      onTap: _preguntas.isEmpty
          ? null
          : () {
              setState(() {
                _tienda = t;
                _indice = 0;
                _vista = _VistaSupervisor.paso;
                _errorPaso = null;
                _sincronizarObsPaso();
              });
              if (_scroll.hasClients) _scroll.jumpTo(0);
            },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(12)),
              child: Text(
                badge,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: c.fg,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(nombre, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: p.label)),
                  const SizedBox(height: 2),
                  Text(sub, style: TextStyle(fontSize: 13, color: p.label2)),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: p.label3, size: 22),
          ],
        ),
      ),
    );
  }

  Widget _vistaPaso(SupPaleta p) {
    if (_preguntas.isEmpty) {
      return SupInsetGroup(
        padding: const EdgeInsets.all(24),
        children: [
          Text('No hay preguntas activas en la plantilla.', textAlign: TextAlign.center, style: TextStyle(color: p.label2)),
        ],
      );
    }
    final pr = _preguntas[_indice];
    final clave = aTexto(pr['clave']);
    final titulo = aTexto(pr['titulo']);
    final esObs = aTexto(pr['tipo']) == 'observacion';
    final r = _resp(clave);
    final est = r.estado;
    final req = !esObs && est == 'no_cumple';
    final showObs = esObs || est == 'no_cumple' || est == 'regular' || r.observacion.isNotEmpty || r.mostrarObs;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_errorPaso != null) _alertaError(p, _errorPaso!),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'PUNTO ${_indice + 1} DE ${_preguntas.length}',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                  color: p.label2,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text(
                esObs ? 'REPORTE LIBRE' : 'EVALUACIÓN',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.tint),
              ),
            ],
          ),
        ),
        SupInsetGroup(
          padding: const EdgeInsets.all(18),
          children: [
            Text(
              titulo,
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, height: 1.25, letterSpacing: -0.3, color: p.label),
            ),
            if (!esObs) ...[
              const SizedBox(height: 16),
              _opcionEstado(p, clave, 'cumple', 'Cumple', Icons.check_rounded, p.green, p.greenInk, p.greenSoft, est == 'cumple'),
              const SizedBox(height: 9),
              _opcionEstado(p, clave, 'regular', 'Regular', Icons.priority_high_rounded, p.orange, p.orangeInk, p.orangeSoft, est == 'regular'),
              const SizedBox(height: 9),
              _opcionEstado(p, clave, 'no_cumple', 'No cumple', Icons.close_rounded, p.red, p.redInk, p.redSoft, est == 'no_cumple'),
              const SizedBox(height: 9),
              _opcionEstado(p, clave, 'na', 'No aplica', Icons.remove_rounded, p.gray, p.label2, p.fill2, est == 'na'),
            ],
            if (showObs) ...[
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      esObs ? 'Requerimientos y observaciones' : (req ? 'Observación obligatoria' : 'Observación'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: req ? p.redInk : p.label2),
                    ),
                  ),
                  if (req) ...[
                    const SizedBox(width: 8),
                    Text('Requerido', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.redInk)),
                  ],
                ],
              ),
              const SizedBox(height: 6),
              TextField(
                key: ValueKey('sup_obs_$clave'),
                controller: _obsCtrl,
                minLines: 3,
                maxLines: 6,
                style: TextStyle(fontSize: 15.5, color: p.label),
                onChanged: (v) {
                  setState(() {
                    _resp(clave).observacion = v;
                    _errorPaso = null;
                  });
                },
                decoration: InputDecoration(
                  hintText: esObs
                      ? 'Detalla requerimientos, novedades o solicitudes de la tienda…'
                      : 'Describe lo observado en este punto…',
                  hintStyle: TextStyle(color: p.label3, fontSize: 15),
                  filled: true,
                  fillColor: p.card2,
                  contentPadding: const EdgeInsets.all(12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: req && r.observacion.trim().isEmpty ? p.red : Colors.transparent, width: 1.4),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: req && r.observacion.trim().isEmpty ? p.red : p.sep, width: req && r.observacion.trim().isEmpty ? 1.5 : 0.7),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: req ? p.red : p.tint, width: 1.6),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (!showObs)
                  _chipHerramienta(
                    p,
                    key: const ValueKey('sup_btn_nota'),
                    icono: Icons.edit_note_rounded,
                    texto: 'Nota',
                    tinted: false,
                    alTocar: () => setState(() => _resp(clave).mostrarObs = true),
                  ),
                _chipHerramienta(
                  p,
                  key: const ValueKey('sup_btn_foto'),
                  icono: Icons.photo_camera_rounded,
                  texto: r.foto != null ? 'Cambiar foto' : 'Foto',
                  tinted: true,
                  alTocar: () => _tomarFoto(clave),
                ),
                if (r.foto != null)
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      GestureDetector(
                        onTap: () => verImagenes(context, [FileImage(r.foto!)], titulo: titulo),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.file(r.foto!, width: 48, height: 48, fit: BoxFit.cover),
                        ),
                      ),
                      Positioned(
                        top: -6,
                        right: -6,
                        child: GestureDetector(
                          onTap: () => setState(() => _resp(clave).foto = null),
                          child: Container(
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(color: p.red, shape: BoxShape.circle),
                            child: const Icon(Icons.close_rounded, size: 14, color: Colors.white),
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  Widget _opcionEstado(
    SupPaleta p,
    String clave,
    String valor,
    String texto,
    IconData icono,
    Color acento,
    Color tinta,
    Color suave,
    bool seleccionada,
  ) {
    return Material(
      color: seleccionada ? suave : p.fill,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        key: ValueKey('sup_opt_${clave}_$valor'),
        borderRadius: BorderRadius.circular(14),
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() {
            _resp(clave).estado = valor;
            _errorPaso = null;
          });
        },
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: seleccionada ? acento : Colors.transparent, width: 1.8),
          ),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: seleccionada ? acento : p.card,
                  shape: BoxShape.circle,
                ),
                child: Icon(icono, size: 17, color: seleccionada ? Colors.white : tinta),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  texto,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: seleccionada ? FontWeight.w700 : FontWeight.w600,
                    color: seleccionada ? tinta : p.label,
                  ),
                ),
              ),
              if (seleccionada) Icon(Icons.check_circle_rounded, color: acento, size: 22),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chipHerramienta(
    SupPaleta p, {
    Key? key,
    required IconData icono,
    required String texto,
    required bool tinted,
    required VoidCallback alTocar,
  }) {
    return Material(
      color: tinted ? p.tintSoft : p.fill,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(999),
        onTap: alTocar,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icono, size: 18, color: tinted ? p.tint : p.label),
              const SizedBox(width: 6),
              Text(
                texto,
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: tinted ? p.tint : p.label),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _vistaRevisar(SupPaleta p) {
    final s = _calcularResumen();
    final color = supColorPuntaje(p, s.pct);
    final faltantes = <({int idx, Map<String, dynamic> pr, bool sinObs})>[];
    for (var i = 0; i < _preguntas.length; i++) {
      final pr = _preguntas[i];
      if (aTexto(pr['tipo']) == 'observacion') continue;
      final r = _resp(aTexto(pr['clave']));
      if (r.estado.isEmpty) {
        faltantes.add((idx: i, pr: pr, sinObs: false));
      } else if (r.estado == 'no_cumple' && r.observacion.trim().isEmpty) {
        faltantes.add((idx: i, pr: pr, sinObs: true));
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_errorPaso != null) _alertaError(p, _errorPaso!),
        SupInsetGroup(
          padding: const EdgeInsets.all(20),
          children: [
            Center(
              child: SupAnilloPorcentaje(
                porcentaje: s.pct,
                color: color,
                centro: supPctTxt(s.pct),
                subtitulo: supEtiquetaResultado(s.resultado),
                tamano: 142,
                grosor: 13,
                tamanoCentro: 26,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              aTexto(_tienda?['nombre']),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: p.label),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                _statCaja(p, '${s.cumple}', 'Cumple', p.greenInk),
                const SizedBox(width: 8),
                _statCaja(p, '${s.regular}', 'Regular', p.orangeInk),
                const SizedBox(width: 8),
                _statCaja(p, '${s.noCumple}', 'No cumple', p.redInk),
                const SizedBox(width: 8),
                _statCaja(p, '${s.na}', 'N/A', p.label),
              ],
            ),
          ],
        ),
        if (faltantes.isNotEmpty) ...[
          SupSectionHeader('Pendientes por completar (${faltantes.length})'),
          SupInsetGroup(
            children: [
              for (var i = 0; i < faltantes.length; i++) ...[
                if (i > 0) const SupSeparador(sangria: 58),
                InkWell(
                  onTap: () => _irAPaso(faltantes[i].idx),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                    child: Row(
                      children: [
                        Container(
                          width: 32,
                          height: 32,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: p.redSoft, borderRadius: BorderRadius.circular(10)),
                          child: Text('${faltantes[i].idx + 1}', style: TextStyle(fontWeight: FontWeight.w800, color: p.redInk)),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(aTexto(faltantes[i].pr['titulo']), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: p.label)),
                              Text(faltantes[i].sinObs ? 'Falta observación de No cumple' : 'Sin responder', style: TextStyle(fontSize: 12.5, color: p.redInk)),
                            ],
                          ),
                        ),
                        Icon(Icons.chevron_right_rounded, color: p.label3),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
        const SupSectionHeader('Observación general (opcional)'),
        SupInsetGroup(
          padding: const EdgeInsets.all(14),
          children: [
            TextField(
              key: const ValueKey('sup_obs_general'),
              controller: _obsGenCtrl,
              minLines: 3,
              maxLines: 5,
              style: TextStyle(fontSize: 15.5, color: p.label),
              decoration: InputDecoration(
                hintText: 'Acuerdos con el líder de tienda o notas generales…',
                hintStyle: TextStyle(color: p.label3, fontSize: 15),
                filled: true,
                fillColor: p.card2,
                contentPadding: const EdgeInsets.all(12),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _statCaja(SupPaleta p, String valor, String etiqueta, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        decoration: BoxDecoration(color: p.card2, borderRadius: BorderRadius.circular(14)),
        child: Column(
          children: [
            Text(
              valor,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: color,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 2),
            Text(etiqueta, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: p.label2)),
          ],
        ),
      ),
    );
  }

  Widget _vistaListo(SupPaleta p) {
    final g = _guardado ?? const <String, dynamic>{};
    final pct = aNum(g['porcentaje']);
    final res = aTexto(g['resultado']);
    final color = res == 'aprobado' ? p.green : (res == 'atencion' ? p.orange : p.red);

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: SupInsetGroup(
        padding: const EdgeInsets.all(22),
        children: [
          Center(
            child: SupAnilloPorcentaje(
              porcentaje: pct,
              color: color,
              centro: supPctTxt(pct),
              subtitulo: aTexto(g['resultado_texto']).isNotEmpty ? aTexto(g['resultado_texto']) : supEtiquetaResultado(res),
              tamano: 146,
              grosor: 13,
              tamanoCentro: 26,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            aTexto(g['codigo']).toUpperCase(),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, letterSpacing: 0.5, color: p.label2),
          ),
          const SizedBox(height: 4),
          Text(
            aTexto(g['location_nombre']),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: p.label),
          ),
          const SizedBox(height: 6),
          Text(
            'La supervisión ya está disponible en el Dashboard de Supervisión Master.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 15, color: p.label2),
          ),
          const SizedBox(height: 22),
          FilledButton(
            key: const ValueKey('sup_btn_ver_dashboard'),
            onPressed: () {
              final id = aInt(g['id']);
              Navigator.of(context).pushReplacement(
                MaterialPageRoute<String>(
                  builder: (_) => CheckinSupervisorTiendaPanelPantalla(api: widget.api, verInicial: id),
                ),
              );
            },
            style: FilledButton.styleFrom(
              backgroundColor: p.tint,
              minimumSize: const Size(double.infinity, 50),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            child: const Text('Ver en Dashboard', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(height: 10),
          FilledButton.tonal(
            key: const ValueKey('sup_btn_listo'),
            onPressed: () => Navigator.of(context).pop(aTexto(g['msg'])),
            style: FilledButton.styleFrom(
              backgroundColor: p.fill,
              foregroundColor: p.label,
              minimumSize: const Size(double.infinity, 48),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            child: const Text('Listo', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  Widget _alertaError(SupPaleta p, String texto) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(color: p.redSoft, borderRadius: BorderRadius.circular(14)),
      child: Row(
        children: [
          Icon(Icons.error_outline_rounded, size: 19, color: p.redInk),
          const SizedBox(width: 8),
          Expanded(child: Text(texto, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: p.redInk))),
        ],
      ),
    );
  }

  Widget _dockInferior(SupPaleta p) {
    final esRevisar = _vista == _VistaSupervisor.revisar;
    final esUltima = _preguntas.isNotEmpty && _indice >= _preguntas.length - 1;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: SupGlassDock(
          child: Row(
            children: [
              if (!esRevisar) ...[
                IconButton(
                  key: const ValueKey('sup_dock_prev'),
                  tooltip: 'Anterior',
                  onPressed: _indice > 0 ? () => _irAPaso(_indice - 1) : null,
                  style: IconButton.styleFrom(
                    backgroundColor: p.fill,
                    foregroundColor: p.label,
                    disabledForegroundColor: p.label3,
                    minimumSize: const Size(48, 48),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  ),
                  icon: const Icon(Icons.chevron_left_rounded, size: 24),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('sup_dock_next'),
                    onPressed: _siguientePaso,
                    style: FilledButton.styleFrom(
                      backgroundColor: p.tint,
                      minimumSize: const Size(0, 48),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Flexible(
                          child: Text(
                            esUltima ? 'Revisar y guardar' : 'Siguiente',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(Icons.chevron_right_rounded, size: 20),
                      ],
                    ),
                  ),
                ),
              ] else ...[
                TextButton(
                  key: const ValueKey('sup_dock_revisar_puntos'),
                  onPressed: _guardando ? null : _abrirHojaPuntos,
                  style: TextButton.styleFrom(
                    backgroundColor: p.fill,
                    foregroundColor: p.label,
                    minimumSize: const Size(0, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                  ),
                  child: const Text('Revisar puntos', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('sup_dock_guardar'),
                    onPressed: _guardando ? null : _guardar,
                    style: FilledButton.styleFrom(
                      backgroundColor: p.green,
                      minimumSize: const Size(0, 48),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                    ),
                    child: _guardando
                        ? Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  _progresoGuardado ?? 'Guardando…',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: Colors.white),
                                ),
                              ),
                            ],
                          )
                        : const Text('Guardar check-in', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Colors.white)),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
