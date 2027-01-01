#!/usr/bin/env python3
"""Copy the released 5.22.0 data, never run Windows executables."""
import argparse
import hashlib
from pathlib import Path
import os
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT/'.build'/'downloads'
BASE = 'https://github.com/aruiki/asteria-downloads/releases/download/v5.22.0/'
PACKAGES = {
    'Asteria64.msi': (102023168, '6c51af2bf9283fe879d3da8c5f49b1449e477d6dd46590db862e4f8adc9a2085'),
    'AsteriaModels64.msi': (1559044096, '7f48aa9697d5b7627690251ad645c7a0d162a32af9d33f55da7007e31607ab22'),
    'AsteriaMitsume64.msi': (452304896, 'be16a7f898ad8dd2700c2fd411e45f8a41ac3eb5b223fb76a8267e2d5336eb44'),
}
MODELS = ('zenz-v2.5-small-q8_0.gguf','genmai-310M-q8_0.gguf','tinyswallow-1.5b-q5_k_m.gguf')
FILES = ('asteria_system.dict','KotoriEnglish.tsv','NOTICE-zenz.txt','NOTICE-tinyswallow.txt')
MITSUME = ('config.json','vocab.json','model.safetensors','english.dat','lexicon.dict',
           'LICENSE','README.md','NOTICE-mitsume.txt')

def valid(path, name):
    size, expected = PACKAGES[name]
    if not path.is_file() or path.stat().st_size != size:
        return False
    digest = hashlib.sha256()
    with path.open('rb') as file:
        for block in iter(lambda:file.read(1024*1024),b''):
            digest.update(block)
    return digest.hexdigest() == expected

def fetch(name):
    CACHE.mkdir(exist_ok=True,parents=True)
    dest = CACHE/name
    if valid(dest,name):
        return dest
    part = dest.with_suffix('.part')
    print(f'{name} を取得中',flush=True)
    subprocess.run(['curl','--proto','=https','--proto-redir','=https','-fLSs','--retry','5',
                    '-o',str(part),BASE+name],check=True)
    if not valid(part,name):
        part.unlink()
        raise ValueError(f'{name} のサイズまたは SHA-256 が一致しません。')
    os.replace(part,dest)
    return dest

def copy_files(folder, out, required):
    # On macOS the temporary root may be /var, a symlink to /private/var.
    folder = folder.resolve()
    found = set()
    for file in folder.rglob('*'):
        if not file.is_file() or file.is_symlink() or folder not in file.resolve().parents:
            continue
        name = file.name
        if name in required:
            if name in found or file.stat().st_size==0:
                raise ValueError(name)
            if name in MODELS:
                with file.open('rb') as stream:
                    if stream.read(4)!=b'GGUF':
                        raise ValueError(name)
            found.add(name)
        elif name=="KotoriEnglish-source.json":
            shutil.copyfile(file,out/name)
            continue
        elif name=="english.dat":
            (out/'mitsume').mkdir(exist_ok=True)
            shutil.copyfile(file,out/'mitsume'/name)
            continue
        elif not (name.lower().endswith('.txt') and name.upper().startswith(('LICENSE','NOTICE','THIRD_PARTY'))):
            continue
        shutil.copyfile(file,out/name)
    missing = set(required)-found
    if missing:
        raise ValueError('データ不足 '+str(sorted(missing)))

def stage(out, dictionary_only):
    plan = [('Asteria64.msi', out, FILES)]
    if not dictionary_only:
        plan.extend([('AsteriaModels64.msi', out, MODELS),
                     ('AsteriaMitsume64.msi', out/'mitsume', MITSUME)])
    for name,dest,required in plan:
        dest.mkdir(parents=True,exist_ok=True)
        msi = fetch(name)
        with tempfile.TemporaryDirectory(dir=CACHE) as tmp:
            subprocess.run(['msiextract','-C',tmp,str(msi)],stdout=subprocess.DEVNULL,check=True)
            copy_files(Path(tmp).resolve(),dest,required)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('out',type=Path)
    parser.add_argument('--dictionary-only',action='store_true')
    args=parser.parse_args()
    stage(args.out,args.dictionary_only)
