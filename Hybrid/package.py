#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Keep the preview independent of Asteria, AsteriaMac and stock Mozc."""
from pathlib import Path
import plistlib
import re
import sys
import xml.etree.ElementTree as ET

APP = "AsteriaPreview"
VERSION = Path(__file__).with_name("VERSION").read_text().strip()
if not re.fullmatch(r"\d+\.\d+\.\d+", VERSION):
    raise ValueError("Invalid preview version")
TITLE = f"Asteria Mac {VERSION} Preview"
DOMAIN = "org.asteriamac.preview"
BUNDLE = f"{DOMAIN}.inputmethod.{APP}"
EXTRA = ("libmitsume_ggml.dylib", "mitsume/model.safetensors", "mitsume/lexicon.dict",
         "mitsume/config.json", "mitsume/vocab.json", "mitsume/single_kanji.LICENSE",
         "mitsume/signs.LICENSE", "mitsume/LICENSE-ggml.txt", "mitsume/NOTICE-Mac.txt")


def edit(p, old, new):
    s = p.read_text()
    if old not in s:
        raise ValueError(f"unexpected source {p}: missing {old}")
    p.write_text(s.replace(old, new))


def fix_uninstaller(path):
    # An OSStatus is nonzero on failure. Do not let an error become true
    # or pass an invalid AuthorizationRef to a later privileged operation.
    edit(path, '''  if (status != errAuthorizationSuccess) {
    return status;
  }

  AuthorizationItem *newItem = new AuthorizationItem();
  if (!newItem) {''', '''  if (status != errAuthorizationSuccess) {''')
    edit(path, "GetPrevilegeRights", "GetPrivilegeRights")
    edit(path, '''  mozc::MacUtil::RemovePrelauncherLoginItem();

  AuthorizationRef auth;''', '''  AuthorizationRef auth = nullptr;''')
    edit(path, '''    AuthorizationFree(auth, kAuthorizationFlagDefaults);
    return;
  }
#ifdef GOOGLE_JAPANESE_INPUT_BUILD''', '''    if (auth != nullptr) AuthorizationFree(auth, kAuthorizationFlagDefaults);
    return;
  }
  mozc::MacUtil::RemovePrelauncherLoginItem();
#ifdef GOOGLE_JAPANESE_INPUT_BUILD''')


def show_version(src):
    # Keep the upstream version in IPC, package receipts and diagnostics.
    ui = src / 'gui/asteria_mac/settings_ui'
    edit(ui/'SettingsItems.swift', 'id: "version", title: "Asteria 日本語入力"',
         f'id: "version", title: "{TITLE}"')
    edit(ui/'SettingsRows.swift', r'Text("バージョン \(model.state.env["version"]',
         r'Text("本家 Asteria \(model.state.env["version"]')
    edit(ui/'SettingsWindow.swift', 'Asteria 日本語入力について', f'{TITLE} について')
    edit(ui/'SettingsModelTest.swift', '  func testSavesOnlyWhatChanged() {',
         '''  func testPreviewVersion() {
    XCTAssertEqual(item("version").title, "''' + TITLE + '''")
  }

  func testSavesOnlyWhatChanged() {''')
    edit(src/'mac/Japanese.lproj/Config.xib', 'title="Asteria について"', f'title="{TITLE} について"')
    edit(src/'mac/English.lproj/Config.xib', 'title="About Asteria"', f'title="About {TITLE}"')


def patch(src):
    mac = src / 'mac'
    installer = mac / 'installer'
    data = src / 'data/asteria_mac'
    if 'MACOS_APP_NAME = "Asteria"' not in (src/'config.bzl').read_text():
        raise ValueError("Unexpected source tree or already applied")
    # No shared launchd labels, executable paths, receipts, model or user data.
    files = [src / f for f in (
        'config.bzl', 'base/mac/mac_util.mm', 'base/const.h', 'build_tools/tweak_info_plist.py',
        'build_tools/tweak_info_plist_strings.py', 'server/Info.plist', 'renderer/mac/Info.plist',
        'rewriter/lm_rewriter.cc', 'mac/build_package.py', 'mac/tweak_installer_files.py',
        'mac/Uninstaller/Uninstaller.mm', 'mac/Uninstaller/DialogsController.mm',
        'mac/ActivatePane/ActivatePane.mm',
        'data/asteria_mac/NOTICE-third-party.txt')]
    files += list((src / 'data/mac').glob('*mozc_tool_info'))
    files += [p for p in installer.rglob('*') if p.is_file() and
              (p.name == 'BUILD.bazel' or p.suffix in ('.plist', '.html', '.xml', '.sh', '.strings'))]
    files += list((mac / 'ActivatePane').glob('*.lproj/Localizable.strings'))
    files += list((mac / 'Uninstaller').glob('Japanese.lproj/InfoPlist.strings'))
    for p in files:
        s = p.read_text()
        for old, new in (
            ('dev.stemstudio', DOMAIN), ('.inputmethod.Asteria', '.inputmethod.'+APP),
            ('.pkg.Asteria', '.pkg.'+APP), ('AsteriaConverter', APP+'Converter'),
            ('AsteriaRenderer', APP+'Renderer'), ('Asteria.app', APP+'.app'),
            ('Application Support/Asteria', 'Application Support/'+APP),
            ('/Applications/Asteria', '/Applications/'+APP),
            ('Asteria を削除', 'Asteria Mac（試験版）を削除'), ('Uninstall Asteria?', 'Uninstall Asteria Preview?'),
            ('add Asteria to', 'add Asteria Preview to'), ('Asteria has', 'Asteria Preview has'),
            ('Asteria couldn’t', 'Asteria Preview couldn’t'), ('Asteria was', 'Asteria Preview was'),
            ('Asteria.event.', APP+'.event.'), ('Asteria 日本語入力', 'Asteria Mac（試験版）'),
            ('(Asteria)', '(Asteria Preview)'), ('Asteria の削除', 'Asteria Mac（試験版）の削除'),
            ('<b>Asteria</b>', '<b>Asteria Preview</b>'),
            ('"$uid" Asteria\n', '"$uid" '+APP+'\n'),
        ):
            s = s.replace(old, new)
        if p.name in ('config.bzl', 'const.h', 'tweak_installer_files.py', 'tweak_info_plist.py',
                      'Localizable.strings'):
            s = s.replace('"Asteria"', '"'+APP+'"').replace("'Asteria'", "'"+APP+"'")
        if p.name == 'tweak_info_plist_strings.py':
            s = s.replace("'Asteria'", "'Asteria Preview'")
        if p.name == 'license-intro.html':
            s = s.replace('mitsume-v1-medium の英単語の表','mitsume-v1-medium と変換ライブラリ')
            s = s.replace('English word table from mitsume-v1-medium','Mitsume model and conversion runtime')
            s = '<p>Unofficial Apple Silicon preview · https://github.com/over-keys/AsteriaMac/tree/feature/m2-hybrid</p>\n'+s
        if p.name.startswith('welcome') and p.suffix == '.html':
            note = ('非公式の試験版です。本家の Asteria、従来の Asteria Mac とは設定と学習データが別です。'
                    if p.parent.name == 'ja.lproj' else
                    'This unofficial preview uses its own settings and learning data.')
            s = s.replace('<body>', '<body>\n<p><b>'+note+'</b></p>').replace('1.8 GB','2.4 GB')
        if p.name == 'preflight_template.sh':
            # Never remove a pre-existing Applications folder recursively.
            s = s.replace('rm -Rf "/Applications/'+APP+'"',
                          'for name in ConfigDialog DictionaryTool; do\n'
                          '  link="/Applications/'+APP+'/$name.app"\n'
                          '  [ ! -L "$link" ] || /bin/rm -f "$link"\n'
                          'done')
        if p.name == 'postflight_template.sh':
            s = s.replace('  /usr/bin/pkill -x -U "$uid" TextInputMenuAgent',
                          '  # Leave system UI and other input methods running.')
        p.write_text(s)
    for service in ('Renderer', 'Converter'):
        old = installer/f'LaunchAgents/dev.stemstudio.inputmethod.Asteria.{service}.plist'
        target = old.with_name(f'{BUNDLE}.{service}.plist')
        old.rename(target)
        info = plistlib.loads(target.read_bytes())
        assert info['Label'] == target.stem
        assert info['Program'] == (f'/Library/Input Methods/{APP}.app/Contents/Resources/'
                                    f'{APP}{service}.app/Contents/MacOS/{APP}{service}')
        assert all(k.startswith(target.stem+'.') for k in info['MachServices'])
    ids = {e.get('id') for e in ET.parse(installer/'distribution.xml').iter('pkg-ref')}
    assert ids == {DOMAIN+'.pkg.'+APP, DOMAIN+'.pkg.'+APP+'Models'}
    assert f'kInstallDirName[] = "{APP}"' in (src/'base/const.h').read_text()
    assert BUNDLE in (src/'config.bzl').read_text()
    assert 'rm -Rf' not in (installer/'preflight_template.sh').read_text()
    # Keep the parent folders if the user placed additional files there.
    uninstaller = mac/'Uninstaller/Uninstaller.mm'
    fix_uninstaller(uninstaller)
    show_version(src)
    edit(uninstaller, f'"/Applications/{APP}",',
         ',\n      '.join(f'"/Applications/{APP}/{path}"' for path in
                           ('ConfigDialog.app', 'DictionaryTool.app', '.localized/en.strings',
                            '.localized/ja.strings', f'Uninstall{APP}.app')) + ',')
    edit(uninstaller, f'"/Library/Application Support/{APP}",',
         f'"/Library/Application Support/{APP}/Models",')
    edit(mac/'build_package.py', "if 'AsteriaModels' not in line",
         f"if 'AsteriaModels' not in line and '{APP}Models' not in line")
    edit(data/'BUILD.bazel', '        "mitsume/english.dat",',
         '        "mitsume/english.dat",\n'+
         '\n'.join(f'        "{name}",' for name in EXTRA))
    edit(data/'NOTICE-third-party.txt', 'mitsume の英単語の表(mitsume フォルダーの english.dat)',
         'Mitsume の変換モデル・辞書・CPU ライブラリ（mitsume/NOTICE-Mac.txt 参照）')
    edit(mac/'tweak_installer_files.py', "'.gguf:.dict'", "'.gguf:.dict:.safetensors'")


if __name__ == '__main__':
    patch(Path(sys.argv[1]))
