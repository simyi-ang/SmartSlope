"""Install a pinned cannon-es release from npm. Verify registry SRI before extracting."""
import base64, hashlib, io, json, pathlib, tarfile, urllib.request
root=pathlib.Path(__file__).resolve().parents[1]/'web/engineering/vendor'
with urllib.request.urlopen('https://registry.npmjs.org/cannon-es/0.20.0',timeout=30) as f:
    dist=json.load(f)['dist']
with urllib.request.urlopen(dist['tarball'],timeout=60) as f:
    data=f.read()
if 'sha512-'+base64.b64encode(hashlib.sha512(data).digest()).decode()!=dist['integrity']:
    raise ValueError('Package integrity check failed')
root.mkdir(exist_ok=True)
with tarfile.open(fileobj=io.BytesIO(data),mode='r:gz') as archive:
    for name in ['dist/cannon-es.js','LICENSE']:
        (root/pathlib.Path(name).name).write_bytes(archive.extractfile('package/'+name).read())
print('Cannon ES 0.20.0 ready')
