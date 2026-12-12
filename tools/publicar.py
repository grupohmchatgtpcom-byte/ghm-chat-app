"""Publica la versión de la app que se reparte: los teléfonos la ven solos al abrir la app (23 oct 2026).

1. La versión y la compilación salen del `pubspec.yaml` (y tienen que casar con `lib/config.dart` y con una entrada de
   `assets/novedades.json`, de donde salen las notas: una línea por novedad, «🧾 Título — texto»).
2. El APK es el de GitHub Actions (flujo «APK», artefacto `ghm-chat-apk`) compilado de ESTE commit; si no hay, se lanza
   y se espera. Firmado con la clave de depuración NO se publica: Android no lo instalaría encima del que hay.
3. Con --aplicar, UNA sola conexión SSH (el hosting bloquea la IP si se abren muchas): el APK a
   `storage/app/chat-app/ghm-chat-<versión>.apk` y después su `version.json` (lo que lee `App\\ChatApp\\Version`), los
   dos subidos aparte y renombrados encima (atómico). Se queda el APK anterior por si hay que volver atrás.

Uso: python tools/publicar.py [--local] [--obligatoria] [--aplicar] [--sin-abi] [--republicar]
Con --local, ademas del APK universal (respaldo para apps viejas) se compilan los livianos por arquitectura
(`--split-per-abi`, ~46 MB) y se anuncian en `archivos` del version.json; --sin-abi lo desactiva.
Con --local compila y firma el APK directamente en esta PC usando la clave en Documentos y google-services.json (sin GitHub Actions).
Sin --aplicar solo dice qué publicaría. Pide el OK del usuario: es escribir en producción.
"""
import hashlib
import json
import os
import posixpath
import re
import shutil
import subprocess
import sys
import tempfile
import time
import zipfile

for _flujo in (sys.stdout, sys.stderr):
    _flujo.reconfigure(errors='replace')

APP = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
REPO = 'grupohmchatgtpcom-byte/ghm-chat-app'
HOST = 'p3plmcpnl504343.prod.phx3.secureserver.net'
USER = 'wyb8qbg2vnz9'
KEY = os.path.expanduser(os.path.join('~', '.ssh', 'godaddy'))
CARPETA = '/home/wyb8qbg2vnz9/public_html/sistema.grupohmvenezuela.com/storage/app/chat-app'

aplicar = '--aplicar' in sys.argv
obligatoria = '--obligatoria' in sys.argv
compilar_local = '--local' in sys.argv
sin_abi = '--sin-abi' in sys.argv  # solo el APK universal (sin los livianos por arquitectura)
republicar = '--republicar' in sys.argv  # vuelve a subir la MISMA compilación (p. ej. para añadir los APK por ABI)
archivos_abi = {}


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
    sys.exit('Hay cambios sin commitear: el APK tiene que ser de un commit limpio.')
commit = sh('git', 'rev-parse', 'HEAD')
rama = sh('git', 'rev-parse', '--abbrev-ref', 'HEAD')

if compilar_local:
    candidatos_clave = [
        os.environ.get('GHM_CLAVE_DIR', ''),
        r'F:\USUARIO\Documentos\GHM Chat - clave de firma',
        os.path.expanduser(os.path.join('~', 'Documents', 'GHM Chat - clave de firma')),
    ]
    carpeta_clave = next((c for c in candidatos_clave if c and os.path.isdir(c)), None)
    if not carpeta_clave:
        sys.exit('No encontré la carpeta «GHM Chat - clave de firma» (puedes definir GHM_CLAVE_DIR).')

    p12 = os.path.join(carpeta_clave, 'ghm-chat-firma.p12')
    leeme = os.path.join(carpeta_clave, 'LEEME.txt')
    gs_json = os.path.join(carpeta_clave, 'google-services.json')
    for req_file in (p12, leeme, gs_json):
        if not os.path.isfile(req_file):
            sys.exit(f'Falta {req_file} para compilar localmente.')

    txt_leeme = open(leeme, encoding='utf-8').read()
    m_alias = re.search(r'^Alias:\s*(\S+)', txt_leeme, re.M)
    m_clave = re.search(r'^Contrase.a:\s*(\S+)', txt_leeme, re.M)
    m_sha = re.search(r'([0-9A-Fa-f]{2}(?::[0-9A-Fa-f]{2}){31})', txt_leeme)
    if not (m_alias and m_clave and m_sha):
        sys.exit('No pude leer Alias, Contraseña o huella SHA-256 en LEEME.txt.')
    firma_alias = m_alias.group(1).strip()
    firma_clave = m_clave.group(1).strip()
    sha_esperado = m_sha.group(1).upper()

    gs = json.load(open(gs_json, encoding='utf-8'))
    cliente_gs = next(
        (c for c in gs.get('client', [])
         if c.get('client_info', {}).get('android_client_info', {}).get('package_name') == 'com.grupohmvenezuela.chat_ghm'),
        (gs.get('client') or [{}])[0],
    )
    fcm_project = gs.get('project_info', {}).get('project_id', '')
    fcm_sender = gs.get('project_info', {}).get('project_number', '')
    fcm_app_id = cliente_gs.get('client_info', {}).get('mobilesdk_app_id', '')
    fcm_api_key = (cliente_gs.get('api_key') or [{}])[0].get('current_key', '')
    if not all((fcm_project, fcm_sender, fcm_app_id, fcm_api_key)):
        sys.exit('google-services.json no tiene los 4 campos de Firebase (project_id, project_number, mobilesdk_app_id, current_key).')

    env = os.environ.copy()
    defaults_env = {
        'JAVA_HOME': r'F:\herramientas\jdk-17',
        'ANDROID_HOME': r'F:\herramientas\android-sdk',
        'ANDROID_SDK_ROOT': r'F:\herramientas\android-sdk',
        'GRADLE_USER_HOME': r'F:\herramientas\gradle-cache',
        'ANDROID_USER_HOME': r'F:\herramientas\android-user',
        'PUB_CACHE': r'F:\herramientas\pub-cache',
    }
    for k, v in defaults_env.items():
        if (not env.get(k) or not os.path.isdir(env.get(k, ''))) and os.path.isdir(v):
            env[k] = v
    if not env.get('JAVA_HOME') or not os.path.isfile(os.path.join(env.get('JAVA_HOME', ''), 'bin', 'java.exe')):
        for cand_jdk in (
            os.path.expanduser(r'~\.gradle\jdks\eclipse_adoptium-17-amd64-windows.2'),
            r'C:\Program Files\Android\Android Studio\jbr',
        ):
            if os.path.isfile(os.path.join(cand_jdk, 'bin', 'java.exe')):
                env['JAVA_HOME'] = cand_jdk
                break
    if not env.get('ANDROID_HOME') or not os.path.isdir(env.get('ANDROID_HOME', '')):
        cand_sdk = os.path.join(os.environ.get('LOCALAPPDATA', ''), 'Android', 'Sdk')
        if os.path.isdir(cand_sdk):
            env['ANDROID_HOME'] = cand_sdk
            env['ANDROID_SDK_ROOT'] = cand_sdk
    jdk_bin = os.path.join(env.get('JAVA_HOME', r'F:\herramientas\jdk-17'), 'bin')
    flutter_bat = r'F:\herramientas\flutter\bin\flutter.bat' if os.path.isfile(r'F:\herramientas\flutter\bin\flutter.bat') else 'flutter.bat'
    env['PATH'] = jdk_bin + ';' + os.path.join(env.get('ANDROID_HOME', r'F:\herramientas\android-sdk'), 'platform-tools') + ';' + env.get('PATH', '')

    key_props = os.path.join(APP, 'android', 'key.properties')
    key_props_existia = os.path.exists(key_props)
    try:
        with open(key_props, 'w', encoding='utf-8') as fh:
            fh.write(f"storeFile={p12.replace(os.sep, '/')}\n")
            fh.write(f"storePassword={firma_clave}\n")
            fh.write(f"keyAlias={firma_alias}\n")

        print(f'Compilando el APK de {commit[:8]} localmente (firmado + FCM)…')
        # Limpia artefactos Dart previos: en rutas de Windows con espacios, `flutter_build.d` puede dejar snapshots viejos.
        for _stale in (
            os.path.join(APP, '.dart_tool', 'flutter_build'),
            os.path.join(APP, 'build', 'app', 'intermediates', 'flutter'),
        ):
            shutil.rmtree(_stale, ignore_errors=True)
        if subprocess.run([flutter_bat, 'pub', 'get'], cwd=APP, env=env).returncode != 0:
            sys.exit('Falló flutter pub get al preparar la compilación local.')
        r_build = subprocess.run(
            [
                flutter_bat, 'build', 'apk', '--release',
                '--target-platform=android-arm,android-arm64',
                f'--dart-define=FCM_API_KEY={fcm_api_key}',
                f'--dart-define=FCM_APP_ID={fcm_app_id}',
                f'--dart-define=FCM_SENDER_ID={fcm_sender}',
                f'--dart-define=FCM_PROJECT_ID={fcm_project}',
            ],
            cwd=APP,
            env=env,
        )
        if r_build.returncode != 0:
            sys.exit('Falló la compilación local del APK.')
        if not sin_abi:
            _universal = os.path.join(tempfile.mkdtemp(prefix='ghm-apk-uni-'), 'app-release.apk')
            shutil.copyfile(os.path.join(APP, 'build', 'app', 'outputs', 'flutter-apk', 'app-release.apk'), _universal)
            print('Compilando también los APK livianos por arquitectura (--split-per-abi)…')
            r_split = subprocess.run(
                [
                    flutter_bat, 'build', 'apk', '--release', '--split-per-abi',
                    f'--dart-define=FCM_API_KEY={fcm_api_key}',
                    f'--dart-define=FCM_APP_ID={fcm_app_id}',
                    f'--dart-define=FCM_SENDER_ID={fcm_sender}',
                    f'--dart-define=FCM_PROJECT_ID={fcm_project}',
                ],
                cwd=APP,
                env=env,
            )
            if r_split.returncode != 0:
                sys.exit('Falló la compilación local de los APK por arquitectura.')
    finally:
        if not key_props_existia and os.path.exists(key_props):
            os.remove(key_props)

    apk = os.path.join(APP, 'build', 'app', 'outputs', 'flutter-apk', 'app-release.apk')
    if not sin_abi:
        apk = _universal
    if not os.path.isfile(apk):
        sys.exit('No apareció build/app/outputs/flutter-apk/app-release.apk tras compilar.')

    # AGP 8+ firma con APK Signature Scheme v2/v3 (sin JAR v1): `apksigner` verifica el certificado en v1/v2/v3.
    bt_root = os.path.join(env.get('ANDROID_HOME', r'F:\herramientas\android-sdk'), 'build-tools')
    nombre_apksigner = 'apksigner.bat' if os.name == 'nt' else 'apksigner'
    candidatos_apksigner = []
    if os.path.isdir(bt_root):
        for vdir in os.listdir(bt_root):
            ruta_as = os.path.join(bt_root, vdir, nombre_apksigner)
            if os.path.isfile(ruta_as):
                clave_v = tuple(int(x) for x in re.findall(r'\d+', vdir))
                candidatos_apksigner.append((clave_v, ruta_as))
    if not candidatos_apksigner:
        sys.exit(f'No encontré {nombre_apksigner} en {bt_root} para verificar la firma del APK.')
    apksigner = sorted(candidatos_apksigner)[-1][1]

    cert = subprocess.run([apksigner, 'verify', '--print-certs', apk], capture_output=True, text=True, env=env)
    sha_hex = sha_esperado.replace(':', '').lower()
    if cert.returncode != 0 or sha_hex not in cert.stdout.lower():
        sys.exit('Ese APK NO quedó firmado con la clave definitiva (la huella SHA-256 no coincide): no se publica.')
    def _verificar_contenido_apk(ruta_apk, etiqueta):
        with zipfile.ZipFile(ruta_apk) as zf:
            rutas_nov = [n for n in zf.namelist() if n.endswith('assets/novedades.json')]
            if not rutas_nov:
                sys.exit(f'El APK {etiqueta} no contiene assets/novedades.json.')
            primera = ( json.loads(zf.read(rutas_nov[0]).decode('utf-8')) or [{}] )[0]
            if primera.get('version') != version or int(primera.get('build', 0)) != build:
                sys.exit(
                    f'El APK {etiqueta} empaquetó assets viejos ({primera.get("version")}+{primera.get("build")} '
                    f'en vez de {version}+{build}): compilación abortada.'
                )

    _verificar_contenido_apk(apk, 'universal')
    origen_texto = 'compilación local (firma definitiva verificada)'
    if not sin_abi:
        for nombre_abi in ('armeabi-v7a', 'arm64-v8a', 'x86_64'):
            ruta_abi = os.path.join(APP, 'build', 'app', 'outputs', 'flutter-apk', f'app-{nombre_abi}-release.apk')
            if not os.path.isfile(ruta_abi):
                continue
            c_abi = subprocess.run([apksigner, 'verify', '--print-certs', ruta_abi], capture_output=True, text=True, env=env)
            if c_abi.returncode != 0 or sha_hex not in c_abi.stdout.lower():
                sys.exit(f'El APK {nombre_abi} NO quedó firmado con la clave definitiva: no se publica.')
            _verificar_contenido_apk(ruta_abi, nombre_abi)
            archivos_abi[nombre_abi] = ruta_abi
        if not archivos_abi:
            sys.exit('No aparecieron los APK por arquitectura tras compilar con --split-per-abi.')
else:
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
    origen_texto = f'ejecución {r["databaseId"]}'

datos = open(apk, 'rb').read()
archivo = f'ghm-chat-{version}.apk'
_json = {'version': version, 'build': build, 'archivo': archivo, 'notas': notas, 'obligatoria': obligatoria}
if archivos_abi:
    _json['archivos'] = {a: f'ghm-chat-{version}-{a}.apk' for a in archivos_abi}
json_version = json.dumps(_json, ensure_ascii=False, indent=2).encode('utf-8')

print(f'GHM Chat {version} (compilación {build}) de {commit[:8]}, {origen_texto}')
print(f'  {archivo}: {len(datos) / 1048576:.1f} MB, sha256 {hashlib.sha256(datos).hexdigest()[:16]}…')
for _a, _r in archivos_abi.items():
    print(f'  ghm-chat-{version}-{_a}.apk: {os.path.getsize(_r) / 1048576:.1f} MB')
print(f'  obligatoria: {"sí" if obligatoria else "no"}')
print('  notas:\n    ' + notas.replace('\n', '\n    '))
if not aplicar:
    print('(simulación: añade --aplicar para publicarla)')
    sys.exit(0)

# ── 3. Una sola conexión ──
import paramiko  # noqa: E402

ssh = paramiko.SSHClient()
ssh.set_missing_host_key_policy(paramiko.AutoAddPolicy())
_pp = os.environ.get('GODADDY_SSH_PASSPHRASE')
if not _pp:
    _f = os.path.join(os.path.dirname(APP), '_clave_ssh.txt')
    if os.path.isfile(_f):
        _pp = open(_f, encoding='utf-8').read().strip()
try:
    _pkey = paramiko.RSAKey.from_private_key_file(KEY, password=_pp or None)
    ssh.connect(HOST, username=USER, pkey=_pkey, timeout=30)
except paramiko.SSHException:
    ssh.connect(HOST, username=USER, key_filename=KEY, passphrase=_pp or None, timeout=30)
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
    if antes and int(antes.get('build', 0)) >= build and not republicar:
        sys.exit(f'Arriba ya está la {antes.get("version")} (compilación {antes.get("build")}): sube la compilación en el pubspec.')

    # Primero el APK entero; solo después el JSON que lo anuncia.
    destino = posixpath.join(CARPETA, archivo)
    with sftp.open(destino + '.up_tmp', 'wb') as fh:
        fh.set_pipelined(True)
        fh.write(datos)
    if sftp.stat(destino + '.up_tmp').st_size != len(datos):
        sys.exit('El APK no llegó entero; no se publicó nada.')
    sftp.posix_rename(destino + '.up_tmp', destino)
    for _a, _r in archivos_abi.items():
        _d = posixpath.join(CARPETA, f'ghm-chat-{version}-{_a}.apk')
        _datos = open(_r, 'rb').read()
        with sftp.open(_d + '.up_tmp', 'wb') as fh:
            fh.set_pipelined(True)
            fh.write(_datos)
        if sftp.stat(_d + '.up_tmp').st_size != len(_datos):
            sys.exit(f'El APK {_a} no llegó entero; no se publicó el JSON.')
        sftp.posix_rename(_d + '.up_tmp', _d)
    with sftp.open(posixpath.join(CARPETA, 'version.json.up_tmp'), 'wb') as fh:
        fh.write(json_version)
    sftp.posix_rename(posixpath.join(CARPETA, 'version.json.up_tmp'), posixpath.join(CARPETA, 'version.json'))

    # Se queda el anterior (para volver atrás: su version.json se rehace a mano); los más viejos se borran.
    guardar = {archivo, (antes or {}).get('archivo'), *_json.get('archivos', {}).values(), *((antes or {}).get('archivos') or {}).values()}
    for f in sftp.listdir(CARPETA):
        if f.endswith('.apk') and f not in guardar and not republicar:
            sftp.remove(posixpath.join(CARPETA, f))
    arriba = json.loads(sftp.open(posixpath.join(CARPETA, 'version.json')).read().decode('utf-8'))
    print(f'Publicada: {arriba["version"]} (compilación {arriba["build"]}), {sftp.stat(destino).st_size} bytes.')
    print('En la carpeta:', ', '.join(sorted(sftp.listdir(CARPETA))))
finally:
    sftp.close()
    ssh.close()
