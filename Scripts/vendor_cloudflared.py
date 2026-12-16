#!/usr/bin/env python3
"""Vendor both official macOS connector slices into a universal app resource."""
from pathlib import Path
import hashlib, io, subprocess, tarfile, tempfile, urllib.request

VERSION = '2026.10.7'
# GitHub release asset SHA-256 digests from Cloudflare's release API.
DIGESTS = {
    'amd64': '02f3edfd87684dd5b705607688e4eb4b323f6e777b81e7b3a85af556aa356848',
    'arm64': '3586ccf397e98e5f437e60e7c307ca6ac463e110580503af8bb8e6f9ebf831bd',
}
root = Path(__file__).resolve().parents[1]
resources = root / 'Resources'
resources.mkdir(exist_ok=True)
with tempfile.TemporaryDirectory(prefix='witness-cloudflared-') as folder:
    slices = []
    for arch, checksum in DIGESTS.items():
        url = f'https://github.com/cloudflare/cloudflared/releases/download/{VERSION}/cloudflared-darwin-{arch}.tgz'
        payload = urllib.request.urlopen(url, timeout=90).read()
        if hashlib.sha256(payload).hexdigest() != checksum:
            raise RuntimeError(f'Checksum mismatch for {arch}')
        with tarfile.open(fileobj=io.BytesIO(payload), mode='r:gz') as archive:
            members = [m for m in archive.getmembers() if Path(m.name).name == 'cloudflared' and m.isfile()]
            if len(members) != 1:
                raise RuntimeError('Expected one connector binary')
            binary = archive.extractfile(members[0]).read()
        output = Path(folder) / f'cloudflared-{arch}'
        output.write_bytes(binary)
        output.chmod(0o755)
        # SEC-A-08: the archive digest comes from the same release API, so also
        # require Cloudflare's own Developer ID signature before re-signing.
        subprocess.run(['codesign', '--verify', '--strict', '-v', str(output)], check=True)
        details = subprocess.run(['codesign', '-dvv', str(output)], capture_output=True, text=True).stderr
        if 'Authority=Developer ID Application: Cloudflare' not in details:
            raise RuntimeError(f'{arch} slice is not signed with a Cloudflare Developer ID')
        team = next((l for l in details.splitlines() if l.startswith('TeamIdentifier=')), 'TeamIdentifier=?')
        print(f'{arch}: Cloudflare signature verified ({team})')
        slices.append(str(output))
    subprocess.run(['lipo', '-create', *slices, '-output', str(resources / 'cloudflared')], check=True)
    (resources / 'cloudflared').chmod(0o755)
    subprocess.run(['codesign', '--force', '--sign', '-', str(resources / 'cloudflared')], check=True)
    digest = hashlib.sha256((resources / 'cloudflared').read_bytes()).hexdigest()
    # Reviewed with the binary; validate_release.swift refuses a mismatch.
    (resources / 'cloudflared.sha256').write_text(f'{digest}  cloudflared\n')
license_url = f'https://raw.githubusercontent.com/cloudflare/cloudflared/{VERSION}/LICENSE'
(resources / 'cloudflared-LICENSE.txt').write_bytes(urllib.request.urlopen(license_url, timeout=30).read())
print(f'Vendored cloudflared {VERSION}; both upstream archive digests verified.')
