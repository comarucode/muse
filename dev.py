"""Build and sign a Muse development APK with a source snapshot."""
from pathlib import Path
import argparse, os, re, shutil, subprocess, tarfile, tempfile, zipfile

ROOT = Path(__file__).resolve().parent
CERT = 'e8cc8c2b947091baa28a1bc84fd0e828dd000b8741b1de0d664bb9b9ecc4f7b7'
PREFIX = 'assets/muse-pack/'

def files():
    for name in ['README.md','START.md','dev.py','pubspec.yaml','pubspec.lock',
                 'analysis_options.yaml','.metadata','.gitignore','preview.png',
                 'android/gradlew','android/gradlew.bat','android/gradle.properties',
                 'android/build.gradle.kts','android/settings.gradle.kts',
                 'android/app/build.gradle.kts','android/app/proguard-rules.pro',
                 'android/.gitignore','android/app/.gitignore']:
        if Path(name).is_file():
            yield Path(name)
    # The iPhone project and the CI that builds it travel too.
    skip = {'Generated.xcconfig','flutter_export_environment.sh',
            'GeneratedPluginRegistrant.h','GeneratedPluginRegistrant.m'}
    for folder in ['ios','.github/workflows']:
        for p in sorted(Path(folder).rglob('*')):
            if (p.is_file() and not p.is_symlink() and p.name not in skip
                and 'ephemeral' not in p.parts and 'Pods' not in p.parts
                and 'xcuserdata' not in p.parts):
                yield p
    # Muse for PC: the Rust crate, without its build folder.
    for name in ['desktop/Cargo.toml','desktop/Cargo.lock','desktop/build.rs','desktop/.gitignore']:
        if Path(name).is_file():
            yield Path(name)
    for folder in ['desktop/src','desktop/assets','desktop/installer']:
        for p in sorted(Path(folder).rglob('*')):
            if p.is_file() and not p.is_symlink():
                yield p
    for folder in ['lib','test','assets','shaders','android/app/src','android/gradle/wrapper']:
        for p in sorted(Path(folder).rglob('*')):
            if (p.is_file() and not p.is_symlink() and p.name != 'GeneratedPluginRegistrant.java'
                and p.suffix.lower() in {'.dart','.kt','.kts','.java','.xml','.png','.webp',
                '.jpg','.svg','.ttf','.otf','.txt','.frag','.vert','.jar','.properties','.json','.arb'}
                and not any(x.startswith('.') for x in p.parts)):
                yield p

def key_md(key):
    """KEY.md: everything needed to sign a Muse update with the bundled key."""
    info = subprocess.check_output(['keytool','-list','-v','-keystore',str(key),
        '-storepass','android','-alias','androiddebugkey'],text=True)
    def field(name):
        m = re.search(r'^\s*'+re.escape(name)+r':\s*(.+)$', info, re.M)
        return m.group(1).strip() if m else '—'
    return f'''# Ключ подписи Muse

Файл ключа лежит рядом: `debug.keystore` (внутри APK — `{PREFIX}debug.keystore`).
Им подписан этот APK, и им же нужно подписывать обновления: иначе Android
не поставит новую версию поверх старой.

| | |
|---|---|
| Файл | `debug.keystore` |
| Тип хранилища | {field('Keystore type') if 'Keystore type' in info else 'PKCS12'} |
| Пароль хранилища | `android` |
| Alias | `androiddebugkey` |
| Пароль ключа | `android` |
| Владелец | {field('Owner')} |
| Действует | {field('Valid from').replace(' until: ', ' — ')} |
| Алгоритм | {field('Subject Public Key Algorithm')}, {field('Signature algorithm name')} |
| SHA-1 | `{field('SHA1')}` |
| SHA-256 | `{field('SHA256')}` |

## Достать из APK

APK — это zip: `unzip Muse-dev.apk '{PREFIX}*'`. Рядом с ключом лежат
`source.tar.gz` (исходники этой версии), `README.md` и этот файл.

## Подписать

```
python3 dev.py --key path/to/debug.keystore
```

или вручную:

```
apksigner sign --ks debug.keystore --ks-key-alias androiddebugkey \\
  --ks-pass pass:android --key-pass pass:android app.apk
apksigner verify --print-certs app.apk   # SHA-256 должен совпасть с таблицей
```

Ключ открыт всем, у кого есть этот APK: кто угодно может подписать им свою
сборку. Это осознанный выбор для dev-сборок Muse.
'''

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--apk', type=Path, help='already built APK of this source revision')
    parser.add_argument('--key', type=Path, default=Path.home()/'.android/Muse-dev.keystore')
    parser.add_argument('--out', type=Path, default=Path('Muse-dev.apk'))
    args = parser.parse_args()
    key, dest = args.key.resolve(), args.out.resolve()
    apk = args.apk.resolve() if args.apk else ROOT/'build/app/outputs/flutter-apk/app-release.apk'
    if not key.is_file() or dest in (key, apk) or dest.suffix != '.apk':
        parser.error('Check key and output paths')
    os.chdir(ROOT)
    if not args.apk:
        subprocess.run(['flutter','build','apk','--release','--target-platform','android-arm64',
                        '--no-tree-shake-icons','--dart-define=MUSE_YT=true'],check=True)
    with tempfile.TemporaryDirectory() as tmp:
        temp = Path(tmp)
        src = temp/'source.tar.gz'
        with tarfile.open(src,'w:gz') as t:
            for p in files():
                if p.resolve() != key and ROOT in p.resolve().parents:
                    t.add(p,arcname='muse/'+p.as_posix(),recursive=False)
        raw, aligned, signed = [temp/n for n in ('raw.apk','aligned.apk','signed.apk')]
        with zipfile.ZipFile(apk) as old, zipfile.ZipFile(raw,'w') as new:
            for z in old.infolist():
                n = z.filename
                if n.startswith(PREFIX) or re.fullmatch(r'META-INF/(MANIFEST.MF|[^/]+\.(SF|RSA|EC|DSA))',n,re.I):
                    continue
                data = old.read(z)
                z.extra = b''
                new.writestr(z,data)
            new.write(src,PREFIX+src.name)
            new.write(key,PREFIX+'debug.keystore',zipfile.ZIP_DEFLATED)
            new.write('README.md',PREFIX+'README.md',zipfile.ZIP_DEFLATED)
            new.writestr(PREFIX+'KEY.md',key_md(key),zipfile.ZIP_DEFLATED)
        subprocess.run(['zipalign','-P','16','4',raw,aligned],check=True)
        subprocess.run(['apksigner','sign','--ks',key,'--ks-key-alias','androiddebugkey',
                        '--ks-pass','pass:android','--key-pass','pass:android',
                        '--v4-signing-enabled','false','--out',signed,aligned],check=True)
        report = subprocess.check_output(['apksigner','verify','--print-certs',signed],text=True)
        if CERT not in report.lower():
            raise SystemExit('Unexpected Muse certificate')
        subprocess.run(['zipalign','-c','-P','16','4',signed],check=True)
        dest.parent.mkdir(parents=True,exist_ok=True)
        shutil.copyfile(signed,dest)
        print(dest, report, sep='\n')

if __name__ == '__main__':
    main()
