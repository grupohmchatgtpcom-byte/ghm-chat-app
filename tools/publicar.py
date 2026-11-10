"""Publica la versión de la app que se reparte: los teléfonos la ven solos al abrir la app (23 oct 2026).

1. La versión y la compilación salen del `pubspec.yaml` (y tienen que casar con `lib/config.dart` y con una entrada de
   `assets/novedades.json`, de donde salen las notas: una línea por novedad, «🧾 Título — texto»).
2. El APK es el de GitHub Actions (flujo «APK», artefacto `ghm-chat-apk`) compilado de ESTE commit; si no hay, se lanza
   y se espera. Firmado con la clave de depuración NO se publica: Android no lo instalaría encima del que hay.
3. Con --aplicar, UNA sola conexión SSH (el hosting bloquea la IP si se abren muchas): el APK a
   `storage/app/chat-app/ghm-chat-<versión>.apk` y después su `version.json` (lo que lee `App\\ChatApp\\Version`), los
   dos subidos aparte y renombrados encima (atómico). Se queda el APK anterior por si hay que volver atrás.

Uso: python tools/publicar.py [--obligatoria] [--aplicar]
Sin --aplicar solo dice qué publicaría. Pide el OK del usuario: es escribir en producción.
"""
import hashlib
import json
import os
import posixpath
import re
import subprocess
import sys
import tempfile
import time

APP = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPO = 'grupohmchatgtpcom-byte/ghm-chat-app'
HOST = 'p3plmcpnl504343.prod.phx3.secureserver.net'
USER = 'wyb8qbg2vnz9'
KEY = os.path.expanduser(os.path.join('~', '.ssh', 'godaddy'))
CARPETA = '/home/wyb8qbg2vnz9/public_html/sistema.grupohmvenezuela.com/storage/app/chat-app'

aplicar = '--aplicar' in sys.argv
obligatoria = '--obligatoria' in sys.argv


def sh(*cmd, entrada=None):
    r = subprocess.run(cmd, cwd=APP, capture_output=True, input=entrada)
    if r.returncode != 0:
        sys.exit(f'Falló {" ".join(cmd)}:\n{r.stderr.decode(errors="replace")}')
    return r.stdout.decode(errors='replace').strip()


# ── 1. La versión y sus notas ──
pubspec = open(os.path.join(APP, 'pubspec.yaml'), encoding='utf-8').read()
m = re.search(r'^version:\s*([0-9.]+)\+(\d+)\s*$', pubspec, re.M)
if not m:
    sys.exit('No encontré «version: X.Y.Z+N» en pubspec.yaml.')
version, build = m.group(1), int(m.group(2))
config = open(os.path.join(APP, 'lib', 'config.dart'), encoding='utf-8').read()
if f"const versionApp = '{version}';" not in config or f'const buildApp = {build};' not in config:
    sys.exit(f'lib/config.dart no dice {version} (compilación {build}) como el pubspec: súbelos juntos.')
entradas = json.load(open(os.path.join(APP, 'assets', 'novedades.json'), encoding='utf-8'))
entrada = next((e for e in entradas if int(e.get('build', 0)) == build), None)
if not entrada or entrada.get('version') != version:
    sys.exit(f'assets/novedades.json no tiene la entrada de la {version} (compilación {build}).')
lineas = []
for n in entrada.get('novedades', []):
    linea = f"{n.get('emoji') or '✨'} {n['titulo']}"
    if n.get('texto'):
        linea += f" — {n['texto']}"
    lineas.append(linea)
notas = '\n'.join(lineas)

# ── 2. El APK de este commit ──
if sh('git', 'status', '--porcelain', '--untracked-files=no'):
    sys.exit('Hay cambios sin commitear: el APK tiene que ser de un commit que esté en GitHub.')
commit = sh('git', 'rev-parse', 'HEAD')
rama = sh('git', 'rev-parse', '--abbrev-ref', 'HEAD')
if commit not in sh('git', 'ls-remote', 'origin', rama):
    sys.exit(f'El commit {commit[:8]} no está subido a origin/{rama}: haz push primero.')


def ejecucion():
    lista = json.loads(sh('gh', 'run', 'list', '-R', REPO, '--workflow', 'apk.yml', '--commit', commit,
                          '--json', 'databaseId,event,status,conclusion', '--limit', '20'))
    for r in lista:
        if r['event'] in ('workflow_dispatch',) or rama == 'main':
            if r['status'] != 'completed' or r['conclusion'] == 'success':
                return r
    return None


r = ejecucion()
if r is None:
    print(f'Compilando el APK de {commit[:8]} en GitHub Actions…')
    sh('gh', 'workflow', 'run', 'apk.yml', '-R', REPO, '--ref', rama)
    for _ in range(30):
        time.sleep(5)
        r = ejecucion()
        if r:
            break
    if r is None:
        sys.exit('No apareció la ejecución del flujo «APK».')
if r['status'] != 'completed':
    print(f'Esperando la ejecución {r["databaseId"]}…')
    # `gh run watch` a veces vuelve antes de que acabe (un corte de la API, 24 oct 2026): se sigue mirando hasta que
    # la ejecución diga «completed».
    while r['status'] != 'completed':
        subprocess.run(['gh', 'run', 'watch', str(r['databaseId']), '-R', REPO, '--exit-status'], cwd=APP, capture_output=True)
        r = next(x for x in json.loads(sh('gh', 'run', 'list', '-R', REPO, '--workflow', 'apk.yml', '--commit', commit,
                                            '--json', 'databaseId,event,status,conclusion', '--limit', '20')) if x['databaseId'] == r['databaseId'])
        if r['status'] != 'completed':
            time.sleep(15)
if r['conclusion'] != 'success':
    sys.exit(f'La ejecución {r["databaseId"]} terminó en «{r["conclusion"]}».')
registro = sh('gh', 'run', 'view', str(r['databaseId']), '-R', REPO, '--log')
if 'APK firmado con la clave definitiva.' not in registro:
    sys.exit('Ese APK salió con la clave de DEPURACIÓN: Android no lo instalaría encima. Revisa los secretos FIRMA_*.')

# La descarga de GitHub (unos 80 MB) se corta a veces con la red de aquí (26 oct 2026, dos veces seguidas): se
# reintenta, cada vez en una carpeta limpia.
apk = None
for intento in range(1, 7):
    tmp = tempfile.mkdtemp(prefix='ghm-apk-')
    d = subprocess.run(['gh', 'run', 'download', str(r['databaseId']), '-R', REPO, '-n', 'ghm-chat-apk', '-D', tmp],
                       cwd=APP, capture_output=True)
    if d.returncode == 0 and os.path.exists(os.path.join(tmp, 'app-release.apk')):
        apk = os.path.join(tmp, 'app-release.apk')
        break
    # Sin artefacto (la cuota de artefactos llena, 10 nov 2026), el del release `apk-compilaciones`, con el sha.
    nombre = f'app-release-{commit[:12]}.apk'
    d2 = subprocess.run(['gh', 'release', 'download', 'apk-compilaciones', '-R', REPO, '-p', nombre, '-D', tmp, '--clobber'],
                        cwd=APP, capture_output=True)
    if d2.returncode == 0 and os.path.exists(os.path.join(tmp, nombre)):
        apk = os.path.join(tmp, nombre)
        print(f'  sin artefacto: el APK del release ({nombre})')
        break
    d = d if d2.returncode == 0 else d2
    print(f'  la descarga del APK se cortó (intento {intento} de 6): {d.stderr.decode(errors="replace").strip()[:160]}')
    time.sleep(10 * intento)
if apk is None:
    sys.exit('No se pudo bajar el APK de GitHub: revisa la conexión y vuelve a intentarlo.')
datos = open(apk, 'rb').read()
archivo = f'ghm-chat-{version}.apk'
json_version = json.dumps({'version': version, 'build': build, 'archivo': archivo, 'notas': notas, 'obligatoria': obligatoria},
                          ensure_ascii=False, indent=2).encode('utf-8')

print(f'GHM Chat {version} (compilación {build}) de {commit[:8]}, ejecución {r["databaseId"]}')
print(f'  {archivo}: {len(datos) / 1048576:.1f} MB, sha256 {hashlib.sha256(datos).hexdigest()[:16]}…')
print(f'  obligatoria: {"sí" if obligatoria else "no"}')
print('  notas:\n    ' + notas.replace('\n', '\n    '))
if not aplicar:
    print('(simulación: añade --aplicar para publicarla)')
    sys.exit(0)

# ── 3. Una sola conexión ──
import paramiko  # noqa: E402

ssh = paramiko.SSHClient()
ssh.set_missing_host_key_policy(paramiko.AutoAddPolicy())
ssh.connect(HOST, username=USER, key_filename=KEY, timeout=30)
sftp = ssh.open_sftp()
try:
    try:
        sftp.mkdir(CARPETA)
    except IOError:
        pass
    antes = None
    try:
        antes = json.loads(sftp.open(posixpath.join(CARPETA, 'version.json')).read().decode('utf-8'))
    except IOError:
        pass
    if antes and int(antes.get('build', 0)) >= build:
        sys.exit(f'Arriba ya está la {antes.get("version")} (compilación {antes.get("build")}): sube la compilación en el pubspec.')

    # Primero el APK entero; solo después el JSON que lo anuncia.
    destino = posixpath.join(CARPETA, archivo)
    with sftp.open(destino + '.up_tmp', 'wb') as fh:
        fh.set_pipelined(True)
        fh.write(datos)
    if sftp.stat(destino + '.up_tmp').st_size != len(datos):
        sys.exit('El APK no llegó entero; no se publicó nada.')
    sftp.posix_rename(destino + '.up_tmp', destino)
    with sftp.open(posixpath.join(CARPETA, 'version.json.up_tmp'), 'wb') as fh:
        fh.write(json_version)
    sftp.posix_rename(posixpath.join(CARPETA, 'version.json.up_tmp'), posixpath.join(CARPETA, 'version.json'))

    # Se queda el anterior (para volver atrás: su version.json se rehace a mano); los más viejos se borran.
    guardar = {archivo, (antes or {}).get('archivo')}
    for f in sftp.listdir(CARPETA):
        if f.endswith('.apk') and f not in guardar:
            sftp.remove(posixpath.join(CARPETA, f))
    arriba = json.loads(sftp.open(posixpath.join(CARPETA, 'version.json')).read().decode('utf-8'))
    print(f'Publicada: {arriba["version"]} (compilación {arriba["build"]}), {sftp.stat(destino).st_size} bytes.')
    print('En la carpeta:', ', '.join(sorted(sftp.listdir(CARPETA))))
finally:
    sftp.close()
    ssh.close()
