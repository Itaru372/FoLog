import hashlib, json, pathlib, sys
p = pathlib.Path(sys.argv[1])
manifest = json.loads((p / 'manifest.json').read_text())
for f in manifest['files']:
    path = p / f['name']
    if not path.exists() or path.stat().st_size != f['bytes']:
        raise SystemExit('Model missing or incomplete: ' + f['name'])
    hasher = hashlib.sha256()
    with path.open('rb') as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b''):
            hasher.update(chunk)
    digest = hasher.hexdigest()
    if digest != f['sha256']:
        raise SystemExit('Model integrity mismatch: ' + f['name'])
print('Both bundled models verified')
