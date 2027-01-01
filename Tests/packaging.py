from pathlib import Path
import hashlib
import plistlib
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'Tools'))
import assets
import metal

class Packaging(unittest.TestCase):
    def test_mitsume_layout(self):
        # The base package and Mitsume may both provide english.dat.
        # The complete model must never create mitsume/mitsume, overwrite
        # the app's LICENSE, or ship Windows binaries.
        packages={
            'Asteria64.msi':assets.FILES+('english.dat','engine.dll'),
            'AsteriaModels64.msi':assets.MODELS,
            'AsteriaMitsume64.msi':assets.MITSUME+('mitsume_ggml.dll',),
        }
        def extract(args,**kwargs):
            name=args[-1]
            dest=Path(args[2])/'Asteria'
            if name=='AsteriaMitsume64.msi':
                dest=dest/'mitsume'
            dest.mkdir(parents=True)
            for f in packages[name]:
                (dest/f).write_bytes(b'GGUF'+name.encode())
        with tempfile.TemporaryDirectory() as tmp, \
             patch.object(assets,'CACHE',Path(tmp)), \
             patch.object(assets,'fetch',side_effect=lambda name:name) as fetch, \
             patch.object(assets.subprocess,'run',side_effect=extract):
            dest=Path(tmp)/'full'
            assets.stage(dest,False)
            self.assertEqual({p.name for p in (dest/'mitsume').iterdir()},set(assets.MITSUME))
            self.assertEqual((dest/'mitsume/english.dat').read_bytes(),b'GGUFAsteriaMitsume64.msi')
            self.assertFalse((dest/'LICENSE').exists())
            self.assertFalse(list(dest.rglob('*.dll')))
            fetch.reset_mock()
            dest=Path(tmp)/'dictionary'
            assets.stage(dest,True)
            fetch.assert_called_once_with('Asteria64.msi')
            self.assertEqual({p.name for p in (dest/'mitsume').iterdir()},{'english.dat'})
            self.assertFalse(list(dest.rglob('*.gguf')))

    def test_incomplete_mitsume(self):
        with tempfile.TemporaryDirectory() as tmp:
            src=Path(tmp)/'in'
            dst=Path(tmp)/'out'
            src.mkdir()
            dst.mkdir()
            for name in assets.MITSUME:
                (src/name).write_bytes(b'contents')
            (src/'model.safetensors').write_bytes(b'')
            with self.assertRaises(ValueError):
                assets.copy_files(src,dst,assets.MITSUME)
            (src/'model.safetensors').write_bytes(b'model')
            (src/'NOTICE-mitsume.txt').unlink()
            with self.assertRaises(ValueError):
                assets.copy_files(src,dst,assets.MITSUME)

    def test_data_only(self):
        with tempfile.TemporaryDirectory() as tmp:
            src=Path(tmp)/'in'
            dst=Path(tmp)/'out'
            src.mkdir()
            dst.mkdir()
            for f in assets.FILES+assets.MODELS+('engine.dll','updater.exe','obsolete.dat'):
                (src/f).write_bytes(b'GGUF123')
            assets.copy_files(src,dst,assets.FILES)
            self.assertEqual({x.name for x in dst.iterdir()},set(assets.FILES))
            assets.copy_files(src,dst,assets.MODELS)
            self.assertEqual({x.name for x in dst.iterdir()},set(assets.FILES+assets.MODELS))
            model=src/assets.MODELS[0]
            model.write_bytes(b'DATA')
            with self.assertRaises(ValueError): assets.copy_files(src,dst,assets.MODELS)
            model.unlink()
            with self.assertRaises(ValueError): assets.copy_files(src,dst,assets.MODELS)

    def test_symlinked_root(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp)
            (root/'src').mkdir()
            (root/'tmp').symlink_to(root/'src',target_is_directory=True)
            (root/'out').mkdir()
            (root/'src/a').write_bytes(b'abc')
            (root/'src/b').symlink_to(root/'outside')
            (root/'outside').write_bytes(b'skip')
            assets.copy_files(root/'tmp',root/'out',('a',))
            self.assertEqual((root/'out/a').read_bytes(),b'abc')
            with self.assertRaises(ValueError):
                assets.copy_files(root/'tmp',root/'out',('b',))
            self.assertFalse((root/'out/b').exists())

    def test_integrity(self):
        with tempfile.TemporaryDirectory() as tmp:
            f=Path(tmp)/'tmp'
            f.write_bytes(b'abc')
            assets.PACKAGES['fixture']=(3,hashlib.sha256(b'abc').hexdigest())
            self.assertTrue(assets.valid(f,'fixture'))
            f.write_bytes(b'abd')
            self.assertFalse(assets.valid(f,'fixture'))
            f.write_bytes(b'abc0')
            self.assertFalse(assets.valid(f,'fixture'))

    def test_patcher_anchors(self):
        with tempfile.TemporaryDirectory() as tmp:
            f=Path(tmp)/'source'
            f.write_text('abc abc')
            with self.assertRaises(ValueError): metal.edit(f,'abc','ok')
            with self.assertRaises(ValueError): metal.edit(f,'missing','ok')

    def test_plist(self):
        plist=plistlib.loads((ROOT/'Info.plist').read_bytes())
        self.assertEqual(plist['CFBundleExecutable'],'AsteriaMac')
        self.assertEqual(plist['InputMethodServerControllerClass'],'AsteriaController')
        self.assertIn('@implementation '+plist['InputMethodServerControllerClass'],
                      (ROOT/'Sources/Controller.mm').read_text())
        modes=plist['ComponentInputModeDict']
        self.assertEqual(set(modes['tsInputModeListKey']),set(modes['tsVisibleInputModeOrderedArrayKey']))
        self.assertEqual(len(modes['tsInputModeListKey']),2)
        for item in modes['tsInputModeListKey'].values():
            self.assertTrue(item['TISInputSourceID'].startswith(plist['CFBundleIdentifier']+'.'))
            self.assertIn(item['tsInputModeMenuIconFileKey'],('direct.tiff','hiragana.tiff'))

if __name__=='__main__':
    unittest.main()
