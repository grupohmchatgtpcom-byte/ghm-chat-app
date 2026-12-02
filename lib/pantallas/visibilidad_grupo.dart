import 'package:flutter/material.dart';

import '../estado/chats_estado.dart';
import '../modelos/detalle_chat.dart';
import '../modelos/util.dart';
import '../ui/apariencia.dart';
import '../ui/avatar.dart';

/// Configuración de vista restringida de mensajes en un grupo (`ajax/grupos`, `accion=visibilidad`).
/// Permite definir la regla automática para nuevos integrantes, aplicar acciones rápidas a todos los miembros no dueños
/// y alternar miembro por miembro entre «🔒 Solo suyos, respuestas y @» y «👁️ Ve todos los mensajes».
class VisibilidadGrupoPantalla extends StatefulWidget {
  const VisibilidadGrupoPantalla({
    super.key,
    required this.chats,
    required this.conv,
    required this.vistaRestringidaInicial,
    required this.miembros,
  });

  final ChatsEstado chats;
  final int conv;
  final bool vistaRestringidaInicial;
  final List<MiembroGrupo> miembros;

  @override
  State<VisibilidadGrupoPantalla> createState() => _VisibilidadGrupoPantallaState();
}

class _VisibilidadGrupoPantallaState extends State<VisibilidadGrupoPantalla> {
  late bool _vistaRestringida = widget.vistaRestringidaInicial;
  late Set<int> _restringidos = {
    for (final m in widget.miembros)
      if (!m.esDueno && m.soloPropios) m.id,
  };
  final _buscador = TextEditingController();
  String _filtro = '';
  bool _ocupadoGlobal = false;
  final Set<int> _ocupadosUsuario = {};
  bool _huboCambios = false;

  @override
  void dispose() {
    _buscador.dispose();
    super.dispose();
  }

  String _normalizar(String s) => s
      .toLowerCase()
      .replaceAll('á', 'a')
      .replaceAll('é', 'e')
      .replaceAll('í', 'i')
      .replaceAll('ó', 'o')
      .replaceAll('ú', 'u')
      .replaceAll('ü', 'u');

  void _aplicarRespuesta(Map<String, dynamic> r) {
    if (r.containsKey('vista_restringida')) {
      _vistaRestringida = aBool(r['vista_restringida']);
    }
    if (r['restringidos'] is List) {
      _restringidos = (r['restringidos'] as List).map(aInt).where((id) => id > 0).toSet();
    }
    _huboCambios = true;
  }

  void _aviso(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _cambiarReglaNuevos(bool valor) async {
    if (_ocupadoGlobal) return;
    final anterior = _vistaRestringida;
    setState(() {
      _vistaRestringida = valor;
      _ocupadoGlobal = true;
    });
    final (r, error) = await widget.chats.cambiarVisibilidadGrupo(widget.conv, vistaRestringida: valor);
    if (!mounted) return;
    setState(() {
      _ocupadoGlobal = false;
      if (r != null) {
        _aplicarRespuesta(r);
      } else {
        _vistaRestringida = anterior;
      }
    });
    if (error != null) _aviso(error);
  }

  Future<void> _aplicarATodos({required bool restringir}) async {
    if (_ocupadoGlobal) return;
    final antVista = _vistaRestringida;
    final antSet = {..._restringidos};
    setState(() {
      _ocupadoGlobal = true;
      _vistaRestringida = restringir;
      if (restringir) {
        _restringidos = {for (final m in widget.miembros) if (!m.esDueno) m.id};
      } else {
        _restringidos = {};
      }
    });
    final (r, error) = await widget.chats.cambiarVisibilidadGrupo(
      widget.conv,
      vistaRestringida: restringir,
      aplicarATodos: restringir ? 'restringir' : 'liberar',
    );
    if (!mounted) return;
    setState(() {
      _ocupadoGlobal = false;
      if (r != null) {
        _aplicarRespuesta(r);
      } else {
        _vistaRestringida = antVista;
        _restringidos = antSet;
      }
    });
    if (error != null) _aviso(error);
  }

  Future<void> _alternarMiembro(MiembroGrupo m) async {
    if (m.esDueno || _ocupadosUsuario.contains(m.id) || _ocupadoGlobal) return;
    final nuevo = !_restringidos.contains(m.id);
    setState(() {
      _ocupadosUsuario.add(m.id);
      if (nuevo) {
        _restringidos.add(m.id);
      } else {
        _restringidos.remove(m.id);
      }
    });
    final (r, error) = await widget.chats.cambiarVisibilidadGrupo(
      widget.conv,
      usuarioId: m.id,
      soloPropios: nuevo,
    );
    if (!mounted) return;
    setState(() {
      _ocupadosUsuario.remove(m.id);
      if (r != null) {
        _aplicarRespuesta(r);
      } else {
        if (nuevo) {
          _restringidos.remove(m.id);
        } else {
          _restringidos.add(m.id);
        }
      }
    });
    if (error != null) _aviso(error);
  }

  @override
  Widget build(BuildContext context) => TemaDelChat(child: Builder(builder: _construir));

  Widget _construir(BuildContext context) {
    final q = _normalizar(_filtro.trim());
    final filtrados = q.isEmpty
        ? widget.miembros
        : widget.miembros.where((m) => _normalizar('${m.nombre} ${m.cargo}').contains(q)).toList();

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_huboCambios);
      },
      child: Scaffold(
        backgroundColor: pal.pantalla(pal.superficie),
        appBar: AppBar(
          title: const Text('Vista de mensajes'),
          leading: BackButton(onPressed: () => Navigator.of(context).pop(_huboCambios)),
          bottom: _ocupadoGlobal
              ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator(minHeight: 2))
              : const PreferredSize(preferredSize: Size.fromHeight(1), child: Divider()),
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
              child: Text(
                'Quienes tengan vista restringida solo ven sus propios mensajes, respuestas directas, menciones (@Nombre o @todos) y mensajes fijados 📌.',
                style: TextStyle(color: pal.gris, fontSize: 13, height: 1.35),
              ),
            ),
            Container(
              decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(18), border: Border.all(color: pal.borde)),
              clipBehavior: Clip.antiAlias,
              child: Material(
                type: MaterialType.transparency,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SwitchListTile(
                      key: const ValueKey('switch_vista_restringida_nuevos'),
                      value: _vistaRestringida,
                      onChanged: _ocupadoGlobal ? null : _cambiarReglaNuevos,
                      activeThumbColor: pal.azulPrimario,
                      title: Text('Restringir automáticamente a nuevos miembros', style: TextStyle(fontWeight: FontWeight.w600, color: pal.tinta)),
                      subtitle: Text(
                        _vistaRestringida
                            ? 'Todo integrante nuevo entrará viendo solo lo suyo, respuestas y @.'
                            : 'Los nuevos integrantes entrarán viendo todos los mensajes.',
                        style: TextStyle(fontSize: 12.5, color: pal.gris),
                      ),
                    ),
                    const Divider(height: 1),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton(
                            key: const ValueKey('btn_restringir_todos'),
                            onPressed: _ocupadoGlobal ? null : () => _aplicarATodos(restringir: true),
                            child: const Text('🔒 Restringir a todos los miembros'),
                          ),
                          OutlinedButton(
                            key: const ValueKey('btn_liberar_todos'),
                            onPressed: _ocupadoGlobal ? null : () => _aplicarATodos(restringir: false),
                            child: const Text('👁️ Permitir ver todo a todos'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const ValueKey('buscar_miembros_visibilidad'),
              controller: _buscador,
              onChanged: (v) => setState(() => _filtro = v),
              decoration: InputDecoration(
                hintText: 'Buscar miembro…',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _filtro.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear_rounded),
                        onPressed: () {
                          _buscador.clear();
                          setState(() => _filtro = '');
                        },
                      ),
                isDense: true,
                filled: true,
                fillColor: pal.tarjeta,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: pal.borde)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: pal.borde)),
              ),
            ),
            const SizedBox(height: 10),
            Container(
              decoration: BoxDecoration(color: pal.tarjeta, borderRadius: BorderRadius.circular(18), border: Border.all(color: pal.borde)),
              clipBehavior: Clip.antiAlias,
              child: Material(
                type: MaterialType.transparency,
                child: Column(
                  children: [
                    if (filtrados.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text('No hay miembros que coincidan.', style: TextStyle(color: pal.gris)),
                      ),
                    for (var i = 0; i < filtrados.length; i++) ...[
                      if (i > 0) const Divider(height: 1, indent: 68),
                      _FilaMiembroVisibilidad(
                        miembro: filtrados[i],
                        restringido: _restringidos.contains(filtrados[i].id),
                        ocupado: _ocupadoGlobal || _ocupadosUsuario.contains(filtrados[i].id),
                        alAlternar: () => _alternarMiembro(filtrados[i]),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilaMiembroVisibilidad extends StatelessWidget {
  const _FilaMiembroVisibilidad({
    required this.miembro,
    required this.restringido,
    required this.ocupado,
    required this.alAlternar,
  });

  final MiembroGrupo miembro;
  final bool restringido;
  final bool ocupado;
  final VoidCallback alAlternar;

  @override
  Widget build(BuildContext context) {
    final m = miembro;
    final nombre = m.esYo ? 'Tú (${m.nombre})' : m.nombre;
    if (m.esDueno) {
      return ListTile(
        leading: Avatar(id: m.id, titulo: m.nombre, radio: 20, enLinea: m.enLinea, foto: m.foto, usuarioId: m.id),
        title: Text(nombre, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, color: pal.tinta)),
        subtitle: m.cargo.isEmpty ? null : Text(m.cargo, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: pal.gris)),
        trailing: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(color: pal.superficie, borderRadius: BorderRadius.circular(999)),
          child: Text('Dueño · Ve todo', style: TextStyle(fontSize: 11.5, color: pal.tinta2, fontWeight: FontWeight.w600)),
        ),
      );
    }
    final estadoTxt = restringido ? '🔒 Solo suyos, respuestas y @' : '👁️ Ve todos los mensajes';
    final sub = [if (m.cargo.isNotEmpty) m.cargo, estadoTxt].join(' · ');
    return ListTile(
      key: ValueKey('miembro_visibilidad_${m.id}'),
      onTap: ocupado ? null : alAlternar,
      leading: Avatar(id: m.id, titulo: m.nombre, radio: 20, enLinea: m.enLinea, foto: m.foto, usuarioId: m.id),
      title: Text(nombre, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, color: pal.tinta)),
      subtitle: Text(
        sub,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 12.5,
          color: restringido ? pal.oscuro(const Color(0xFFB45309)) : pal.gris,
          fontWeight: restringido ? FontWeight.w600 : FontWeight.normal,
        ),
      ),
      trailing: Switch(
        key: ValueKey('switch_restringir_${m.id}'),
        value: restringido,
        onChanged: ocupado ? null : (_) => alAlternar(),
        activeThumbColor: const Color(0xFFD97706),
      ),
    );
  }
}
