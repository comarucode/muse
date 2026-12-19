"""Glues Muse onto the setup exe: pack.py <setup exe> <folder with Muse.exe> <version> <out exe>.
The folder goes in as tar.xz, then a manifest, then the footer install.rs reads."""
import io, json, lzma, os, struct, sys, tarfile

setup, folder, version, out = sys.argv[1:5]
raw = io.BytesIO()
size = 0
with tarfile.open(fileobj=raw, mode="w", format=tarfile.PAX_FORMAT) as t:
    for root, dirs, files in os.walk(folder):
        dirs.sort()
        for f in sorted(files):
            full = os.path.join(root, f)
            rel = os.path.relpath(full, folder).replace(os.sep, "/")
            size += os.path.getsize(full)
            t.add(full, arcname=rel, recursive=False)
data = lzma.compress(raw.getvalue(), format=lzma.FORMAT_XZ, check=lzma.CHECK_CRC32, preset=9 | lzma.PRESET_EXTREME)
manifest = json.dumps({"version": version, "size": len(raw.getvalue()), "files": size}).encode()
with open(setup, "rb") as f:
    exe = f.read()
with open(out, "wb") as f:
    f.write(exe)
    f.write(data)
    f.write(manifest)
    f.write(struct.pack("<QQ", len(manifest), len(data)))
    f.write(b"MUSEPAK1")
print(f"{out}: setup {len(exe)/1e6:.1f} MB + Muse {len(data)/1e6:.1f} MB (unpacked {size/1e6:.1f} MB)")
