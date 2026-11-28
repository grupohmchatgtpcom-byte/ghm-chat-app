#!/usr/bin/env python3
"""Guardián de release para GHM Chat Android (`android_app`).

Comprueba consistencia local (`pubspec.yaml`, `lib/config.dart`, `assets/novedades.json`),
consulta ramas remotas `origin/app-*` y, si se pasa `--prod`, valida el `version.json`
real de producción para evitar colisiones de versión o `build` entre desarrolladores.
"""

import argparse
import json
import os
import re
import subprocess
import sys
from pathlib import Path

APP = Path(__file__).resolve().parent.parent
ROOT = APP.parent


def leer_local():
    pubspec = (APP / 'pubspec.yaml').read_text(encoding='utf-8')
    m = re.search(r'^version:\s*([0-9.]+)\+(\d+)\s*$', pubspec, re.M)
    if not m:
        sys.exit('ERROR: No se encontró `version: X.Y.Z+N` en pubspec.yaml')
    version, build = m.group(1), int(m.group(2))

    cfg = (APP / 'lib' / 'config.dart').read_text(encoding='utf-8')
    if f"const versionApp = '{version}';" not in cfg or f'const buildApp = {build};' not in cfg:
        sys.exit(f'ERROR: lib/config.dart no coincide con pubspec.yaml ({version}+{build})')

    nov = json.loads((APP / 'assets' / 'novedades.json').read_text(encoding='utf-8'))
    entrada = next((e for e in nov if e.get('version') == version and int(e.get('build', 0)) == build), None)
    if not entrada:
        sys.exit(f'ERROR: Falta entrada para {version} (build {build}) en assets/novedades.json')

    return version, build


def revisar_ramas_remotas(version: str):
    subprocess.run(['git', 'fetch', 'origin', '--quiet'], cwd=str(APP), check=False)
    out = subprocess.check_output(['git', 'branch', '-r'], cwd=str(APP), text=True)
    ramas = sorted(r.strip() for r in out.splitlines() if 'origin/app-' in r)
    etiqueta = 'origin/app-' + version.replace('.', '')
    ultimas = ramas[-5:]
    print('Ramas remotas recientes:', ', '.join(ultimas) if ultimas else '(ninguna)')
    if etiqueta in ramas:
        print(f'AVISO: Ya existe la rama remota {etiqueta} en GitHub. Verifica si pertenece a otro desarrollador.')


def revisar_prod(build_local: int):
    try:
        import paramiko
    except ImportError:
        sys.exit('ERROR: Falta paramiko para consultar producción (`--prod`).')

    clave_txt = ROOT / '_clave_ssh.txt'
    pw = os.environ.get('GODADDY_SSH_PASSPHRASE') or (clave_txt.read_text(encoding='utf-8').strip() if clave_txt.is_file() else '')
    if not pw:
        sys.exit('ERROR: Define GODADDY_SSH_PASSPHRASE o _clave_ssh.txt para consultar producción.')

    pkey = paramiko.RSAKey.from_private_key_file(r'C:\Users\Usuario\.ssh\godaddy', password=pw)
    ssh = paramiko.SSHClient()
    ssh.set_missing_host_key_policy(paramiko.AutoAddPolicy())
    ssh.connect('p3plmcpnl504343.prod.phx3.secureserver.net', username='wyb8qbg2vnz9', pkey=pkey, timeout=20)
    try:
        sftp = ssh.open_sftp()
        try:
            raw = sftp.open('/home/wyb8qbg2vnz9/public_html/sistema.grupohmvenezuela.com/storage/app/chat-app/version.json').read().decode('utf-8')
            v = json.loads(raw)
            print(f'Producción actual: {v.get("version")} (build {v.get("build")}), archivo={v.get("archivo")}')
            if int(v.get('build', 0)) >= build_local:
                sys.exit(f'ERROR: El build local ({build_local}) debe ser mayor que el de producción ({v.get("build")}).')
        finally:
            sftp.close()
    finally:
        ssh.close()


def main():
    p = argparse.ArgumentParser(description='Verifica versión y build antes de compilar/publicar GHM Chat.')
    p.add_argument('--prod', action='store_true', help='Compara también contra version.json real de producción.')
    args = p.parse_args()

    version, build = leer_local()
    print(f'Local OK: {version}+{build} (pubspec.yaml, config.dart y novedades.json sincronizados)')
    revisar_ramas_remotas(version)
    if args.prod:
        revisar_prod(build)
    print('VERIFICACION_RELEASE_OK')


if __name__ == '__main__':
    main()
