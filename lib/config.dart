/// Dónde está el sistema. Para probar contra otro servidor se compila con
/// `--dart-define=SERVIDOR=https://…`.
const servidor = String.fromEnvironment('SERVIDOR', defaultValue: 'https://sistema.grupohmvenezuela.com');

/// La API de la app (fase 1, `docs/API.md`).
const apiBase = '$servidor/api/chat/v1';

/// La que se le dice al servidor al vincular (sale en Usuarios › Dispositivos).
/// La sube el `version:` del pubspec; aquí va a mano porque no se puede leer
/// sin otro paquete.
const versionApp = '0.8.5';

/// El número de compilación (lo que va tras el «+» del `version:` del pubspec): la app se actualiza sola si el
/// servidor reparte uno mayor (fase 8). Va a mano por la misma razón que [versionApp]: sube con el pubspec.
const buildApp = 23;
