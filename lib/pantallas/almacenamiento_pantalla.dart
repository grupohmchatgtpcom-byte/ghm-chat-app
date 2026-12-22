import 'package:flutter/material.dart';

import '../api/almacenamiento.dart';
import '../ui/apariencia.dart';
import 'ajustes.dart';

/// «Datos y almacenamiento» (26 oct 2026, como Telegram): cuánto ocupa la caché del chat en el teléfono, por tipo,
/// borrarla y cuánto se conserva lo bajado. Nada se pierde: todo está en el servidor y se vuelve a bajar al mirarlo.
class AlmacenamientoPantalla extends StatefulWidget {
  const AlmacenamientoPantalla({super.key});

  @override
  State<AlmacenamientoPantalla> createState() => _AlmacenamientoPantallaState();
}

const _colores = {
  'fotos': Color(0xFF3E8FE0),
  'videos': Color(0xFF8E6BE8),
  'voz': Color(0xFFF1A33C),
  'documentos': Color(0xFF3FB868),
  'perfiles': Color(0xFFE05A8A),
};

const _coloresOffline = {
  'catalogo_datos': Color(0xFF16A34A),
  'catalogo_fotos': Color(0xFF0EA5E9),
  'tableros_y_carteras': Color(0xFFF59E0B),
};

class _AlmacenamientoPantallaState extends State<AlmacenamientoPantalla> {
  Map<String, int>? _uso;
  Map<String, int>? _usoOffline;
  bool _borrando = false;
  bool _limpiandoFotosOff = false;

  @override
  void initState() {
    super.initState();
    _medir();
  }

  Future<void> _medir() async {
    Map<String, int> m;
    Map<String, int> mo;
    try {
      m = await Almacenamiento.medir();
    } catch (_) {
      // Sin acceso a la caché del teléfono: cero, en vez de quedarse cargando.
      m = {for (final c in Almacenamiento.categorias) c: 0};
    }
    try {
      mo = await Almacenamiento.medirOffline();
    } catch (_) {
      mo = {for (final c in Almacenamiento.categoriasOffline) c: 0};
    }
    if (mounted) {
      setState(() {
        _uso = m;
        _usoOffline = mo;
      });
    }
  }

  int get _total => (_uso ?? const {}).values.fold(0, (a, b) => a + b);
  int get _totalOffline => (_usoOffline ?? const {}).values.fold(0, (a, b) => a + b);

  Future<void> _limpiarFotosOfflineHuerfanas() async {
    setState(() => _limpiandoFotosOff = true);
    final libres = await Almacenamiento.limpiarFotosProductosHuerfanas();
    if (!mounted) return;
    setState(() => _limpiandoFotosOff = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          libres > 0
              ? 'Se liberaron ${Almacenamiento.legible(libres)} de fotos antiguas sin uso.'
              : 'Todas las fotos descargadas pertenecen a productos activos de tus almacenes.',
        ),
      ),
    );
    await _medir();
  }

  Future<void> _borrar() async {
    final uso = _uso ?? const <String, int>{};
    final elegidas = {for (final c in Almacenamiento.categorias) if ((uso[c] ?? 0) > 0) c};
    if (elegidas.isEmpty) return;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (hoja) => StatefulBuilder(
        builder: (hoja, repintar) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
                child: Text('Borrar la caché', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: pal.tinta)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text('Se borra solo del teléfono: todo sigue en el servidor y se vuelve a bajar cuando lo abras.',
                    style: TextStyle(fontSize: 13.5, color: pal.gris, height: 1.35)),
              ),
              for (final c in Almacenamiento.categorias)
                if ((uso[c] ?? 0) > 0)
                  CheckboxListTile(
                    value: elegidas.contains(c),
                    onChanged: (v) => repintar(() => v == true ? elegidas.add(c) : elegidas.remove(c)),
                    activeColor: _colores[c],
                    title: Text(Almacenamiento.nombres[c] ?? c, style: TextStyle(color: pal.tinta)),
                    secondary: Text(Almacenamiento.legible(uso[c] ?? 0), style: TextStyle(color: pal.gris)),
                  ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: elegidas.isEmpty ? null : () => Navigator.pop(hoja, true),
                    child: Text('Borrar ${Almacenamiento.legible(elegidas.fold(0, (a, c) => a + (uso[c] ?? 0)))}'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _borrando = true);
    final libres = await Almacenamiento.borrar(elegidas);
    if (!mounted) return;
    setState(() => _borrando = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Se liberaron ${Almacenamiento.legible(libres)}.')));
    await _medir();
  }

  @override
  Widget build(BuildContext context) {
    final uso = _uso;
    return ListenableBuilder(
      listenable: Apariencia.instancia,
      builder: (context, _) => TemaDelChat(
        child: Scaffold(
          backgroundColor: pal.fondoAgrupado,
          appBar: AppBar(title: const Text('Datos y almacenamiento'), backgroundColor: pal.barra),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 28),
            children: [
              GrupoAjustes(
                titulo: 'Uso del almacenamiento',
                hijos: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                    child: uso == null
                        ? const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator(strokeWidth: 2.4)))
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(Almacenamiento.legible(_total),
                                  style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: -0.5, color: pal.tinta)),
                              Text('en la caché del chat', style: TextStyle(fontSize: 13, color: pal.gris)),
                              const SizedBox(height: 12),
                              _BarraUso(uso: uso),
                              const SizedBox(height: 8),
                              for (final c in Almacenamiento.categorias)
                                Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 5),
                                  child: Row(
                                    children: [
                                      Container(width: 10, height: 10, decoration: BoxDecoration(color: _colores[c], shape: BoxShape.circle)),
                                      const SizedBox(width: 10),
                                      Expanded(child: Text(Almacenamiento.nombres[c] ?? c, style: TextStyle(fontSize: 14.5, color: pal.tinta))),
                                      Text(Almacenamiento.legible(uso[c] ?? 0),
                                          style: TextStyle(fontSize: 14, color: pal.gris, fontFeatures: const [FontFeature.tabularFigures()])),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: uso == null || _total == 0 || _borrando ? null : _borrar,
                        icon: _borrando
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white))
                            : const Icon(Icons.cleaning_services_rounded),
                        label: Text(_total == 0 && uso != null ? 'La caché está vacía' : 'Borrar caché'),
                      ),
                    ),
                  ),
                ],
              ),
              GrupoAjustes(
                titulo: 'Material sin conexión',
                pie: 'Datos descargados (automáticamente a las 12:00 p. m. y 1:00 a. m. en Wi-Fi, o manualmente) para vender, '
                    'visitar, entregar rutas y revisar tableros sin señal.',
                hijos: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                    child: _usoOffline == null
                        ? const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator(strokeWidth: 2.4)))
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                Almacenamiento.legible(_totalOffline),
                                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700, letterSpacing: -0.4, color: pal.tinta),
                              ),
                              Text('listos para usar sin internet', style: TextStyle(fontSize: 13, color: pal.gris)),
                              const SizedBox(height: 12),
                              _BarraUso(
                                uso: _usoOffline!,
                                categorias: Almacenamiento.categoriasOffline,
                                colores: _coloresOffline,
                              ),
                              const SizedBox(height: 8),
                              for (final c in Almacenamiento.categoriasOffline)
                                Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 5),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 10,
                                        height: 10,
                                        decoration: BoxDecoration(color: _coloresOffline[c], shape: BoxShape.circle),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(Almacenamiento.nombresOffline[c] ?? c, style: TextStyle(fontSize: 14.5, color: pal.tinta)),
                                      ),
                                      Text(
                                        Almacenamiento.legible(_usoOffline![c] ?? 0),
                                        style: TextStyle(fontSize: 14, color: pal.gris, fontFeatures: const [FontFeature.tabularFigures()]),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                    child: SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: _usoOffline == null || _limpiandoFotosOff ? null : _limpiarFotosOfflineHuerfanas,
                        icon: _limpiandoFotosOff
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.auto_fix_high_rounded, size: 18),
                        label: const Text('Limpiar fotos de productos sin uso'),
                      ),
                    ),
                  ),
                ],
              ),
              GrupoAjustes(
                titulo: 'Conservar multimedia',
                pie: 'Lo bajado hace más tiempo que eso se borra solo del teléfono (se mira al abrir la app). Sigue en el servidor: '
                    'al volver a abrir una foto o un archivo, se baja otra vez.',
                hijos: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 14),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final e in Almacenamiento.plazos.entries)
                          ChoiceChip(
                            label: Text(e.value),
                            selected: Apariencia.instancia.conservarDias == e.key,
                            onSelected: (_) async {
                              Apariencia.instancia.ponerConservarDias(e.key);
                              final libres = await Almacenamiento.limpiarViejos(e.key);
                              if (!context.mounted) return;
                              if (libres > 0) {
                                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Se liberaron ${Almacenamiento.legible(libres)}.')));
                              }
                              await _medir();
                            },
                          ),
                      ],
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

/// La barra de colores con lo que ocupa cada tipo (como Telegram), con un hueco de 2 puntos entre tramos.
class _BarraUso extends StatelessWidget {
  const _BarraUso({
    required this.uso,
    this.categorias = Almacenamiento.categorias,
    this.colores = _colores,
  });

  final Map<String, int> uso;
  final List<String> categorias;
  final Map<String, Color> colores;

  @override
  Widget build(BuildContext context) {
    final total = uso.values.fold<int>(0, (a, b) => a + b);
    if (total == 0) {
      return Container(height: 10, decoration: BoxDecoration(color: pal.rayaSuave, borderRadius: BorderRadius.circular(5)));
    }
    final tramos = [for (final c in categorias) if ((uso[c] ?? 0) > 0) c];
    return ClipRRect(
      borderRadius: BorderRadius.circular(5),
      child: SizedBox(
        height: 10,
        child: Row(
          children: [
            for (var i = 0; i < tramos.length; i++) ...[
              if (i > 0) const SizedBox(width: 2),
              Expanded(
                flex: ((uso[tramos[i]] ?? 0) * 1000 ~/ total).clamp(1, 1000),
                child: ColoredBox(color: colores[tramos[i]] ?? const Color(0xFF64748B)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
