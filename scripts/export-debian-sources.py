#!/usr/bin/python3
"""Export six independent Debian source packages from the pinned inputs."""
import csv
from pathlib import Path
import shutil
import subprocess
import sys
import tarfile

ROOT = Path(__file__).resolve().parents[1]
PATCHES = {
    'ipu6-drivers': [('ov05c10-control-runtime-pm.patch', 'drivers/media/i2c')],
    'pb16250-camera-kernel': [
        ('ipu-bridge-ov05c10-link-frequency.patch', 'ipu-bridge'),
        ('int3472-handshake-delay.patch', 'int3472'),
        ('cvs-legacy-protocol-host-id.patch', 'cvs'),
        ('cvs-ownership-handshake-debug.patch', 'cvs'),
    ],
}


def run(*args, **kwargs):
    subprocess.run(args, check=True, **kwargs)


def read_tsv(path):
    with path.open() as stream:
        return list(csv.DictReader(stream, delimiter='\t'))


def main():
    if len(sys.argv) != 2:
        raise SystemExit('Usage: export-debian-sources.py NEW_OUTPUT_DIRECTORY')
    out = Path(sys.argv[1]).resolve()
    out.mkdir(parents=True, exist_ok=False)
    versions = {row['source']: row['version'] for row in read_tsv(ROOT / 'packaging/versions.tsv')}
    upstreams = {row['component']: row for row in read_tsv(ROOT / 'sources/revisions.tsv')}
    for source, version in versions.items():
        native = source == 'pb16250-camera'
        upstream_version = version if native else version.rsplit('-', 1)[0]
        parent = out / source
        tree = parent / f'{source}-{upstream_version}'
        tree.mkdir(parents=True)
        if source in upstreams:
            repo = ROOT / 'sources/intel' / source
            revision = upstreams[source]['revision']
            date = subprocess.check_output(['git', '-C', repo, 'show', '-s', '--format=%cs', revision], text=True).strip().replace('-', '')
            if not version.startswith(f'0~git{date}.{revision[:7]}'):
                raise SystemExit(f'{source}: update packaging/versions.tsv for revision {revision}')
            archive = parent / 'checkout.tar'
            with archive.open('wb') as stream:
                run('git', '-C', str(repo), 'archive', revision, stdout=stream)
            run('tar', '-xf', str(archive), '-C', str(tree))
            archive.unlink()
        elif source == 'pb16250-camera-kernel':
            shutil.copytree(ROOT / 'sources/kernel', tree, dirs_exist_ok=True)
            shutil.copy2(ROOT / 'sources/kernel/GPL-2.0', tree / 'LICENSE')
            shutil.copy2(ROOT / 'sources/kernel-source.txt', tree)
        else:
            (tree / 'scripts').mkdir()
            shutil.copytree(ROOT / 'scripts/pipewire-camera', tree / 'scripts/pipewire-camera',
                            ignore=shutil.ignore_patterns('camera-provider', '__pycache__'))
            shutil.copy2(ROOT / 'scripts/pb16250-camera-setup', tree / 'scripts')
            shutil.copy2(ROOT / 'sources/kernel/GPL-2.0', tree / 'LICENSE')
            shutil.copy2(ROOT / 'README.md', tree)
        if not native:
            # Explicit tar invocation retains the vendor .a inputs that
            # dpkg-source's native-format defaults would otherwise exclude.
            orig = parent / f'{source}_{upstream_version}.orig.tar.xz'
            run('tar', '--sort=name', '--mtime=2026-10-08T00:00:00Z', '--owner=0', '--group=0',
                '--numeric-owner', '-cJf', str(orig), '-C', str(parent), tree.name)
            if source == 'ipu6-camera-bins':
                with tarfile.open(orig) as archive:
                    for original in (tree / 'lib').glob('lib*'):
                        if original.is_file():
                            name = f'{tree.name}/lib/{original.name}'
                            if archive.extractfile(name).read() != original.read_bytes():
                                raise RuntimeError(f'Vendor source changed in archive: {name}')
        packaging = tree / 'debian'
        if packaging.exists():
            raise SystemExit(f'{source} already ships debian/: review before overlaying')
        shutil.copytree(ROOT / 'packaging' / source / 'debian', packaging,
                        ignore=shutil.ignore_patterns('__pycache__'))
        for path in packaging.rglob('*'):
            if not path.is_file():
                continue
            text = path.read_text().replace('@VERSION@', version)
            for name, dependency_version in versions.items():
                text = text.replace(f'@{name}@', dependency_version)
            path.write_text(text)
        shutil.copy2(ROOT / 'packaging/common/check-debs.py', packaging)
        shutil.copy2(ROOT / 'sources/revisions.tsv', packaging)
        shutil.copy2(ROOT / 'manual/packaging.md', packaging)
        shutil.copy2(ROOT / 'manual/README.md', packaging / 'manual.md')
        shutil.copy2(ROOT / 'manual/packages.md', packaging / 'packages.md')
        for line in (packaging / 'control').read_text().splitlines():
            if line.startswith('Package: '):
                (packaging / (line.split(': ', 1)[1] + '.docs')).write_text(
                    (packaging / 'docs').read_text() + 'debian/manual.md\ndebian/packages.md\n')
        if source in PATCHES:
            shutil.copy2(ROOT / 'packaging/common/prepare-dkms.py', packaging)
            shutil.copy2(ROOT / 'config/dkms-autoinstall.conf', packaging / 'autoinstall.conf')
            patches = packaging / 'patches'
            patches.mkdir(exist_ok=True)
            series = []
            for name, prefix in PATCHES[source]:
                text = (ROOT / 'patches' / name).read_text()
                # The manual recipe applies these to flat source copies.
                # Quilt patches instead address the upstream tree layout.
                text = text.replace('--- a/', f'--- a/{prefix}/').replace('+++ b/', f'+++ b/{prefix}/')
                (patches / name).write_text(text)
                series.append(name)
            (patches / 'series').write_text('\n'.join(series) + '\n')
        (packaging / 'rules').chmod(0o755)
        run('dpkg-source', '--before-build', str(tree))
        run('dpkg-source', '-b', str(tree), cwd=parent)
        print(f'Source: {parent / (source + "_" + version + ".dsc")}', flush=True)
    (out / 'build-order.tsv').write_text(''.join(f'{source}\t{version}\n' for source, version in versions.items()))


if __name__ == '__main__':
    main()
