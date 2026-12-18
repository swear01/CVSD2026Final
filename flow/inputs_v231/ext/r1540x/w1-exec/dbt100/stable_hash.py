from pathlib import Path
import hashlib,os,sys
base=Path(sys.argv[1]); out=Path(sys.argv[2]); root=base.parent
assert base.is_file() and base.with_name(base.name+'.dat').is_dir()
def hash_file(p):
 digest=hashlib.sha256()
 with p.open('rb') as f:
  for piece in iter(lambda:f.read(1024*1024),b''):
   digest.update(piece)
 return digest.hexdigest()
records=[]
for x in sorted([base,*base.with_name(base.name+'.dat').rglob('*')],key=lambda x:str(x)):
 name=x.relative_to(root)
 if x.is_symlink(): records.append(f'LINK {name} -> {os.readlink(x)}')
 elif x.is_file():records.append(f'{hash_file(x)}  {name}')
assert len(records)>20
manifest=out/'stable_db.manifest'
manifest.write_text('\n'.join(records)+'\n')
(out/'stable_db.sha256').write_text(f'{hash_file(base)}  {base}\n{hash_file(manifest)}  stable_db.manifest\n')
print((out/'stable_db.sha256').read_text(),end='')
