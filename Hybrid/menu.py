#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Add input-menu shortcuts backed by the same server config as SwiftUI."""
from pathlib import Path
import sys


DECLARATIONS = """- (IBAction)hybridAccurate:(id)sender;
- (IBAction)hybridLight:(id)sender;
- (IBAction)hybridLive:(id)sender;
- (IBAction)hybridMultiType:(id)sender;
"""

MENU = r'''- (BOOL)hybridCanChangeOptions {
  return mozcClient_ && ![composedString_ length] && !asteriaProofread_.active &&
         !asteriaFinishing_ && !asteriaRefreshScheduled_;
}

- (NSMenu *)menu {
  // The native XIB is unavailable in a controller test.
  if (!menu_) menu_ = [[NSMenu alloc] initWithTitle:@"Asteria"];
  // Match Mozc's client exclusions without querying the application's selection.
  // The command handlers also validate the client when an action is invoked.
  menu_.autoenablesItems = NO;
  for (NSMenuItem *item in menu_.itemArray) {
    if (item.action == @selector(reconversionClicked:) ||
        item.action == @selector(hybridProofreadClicked:)) {
      item.enabled = CanSelectedRange(clientBundle_) && !asteriaProofread_.active;
    }
  }
  NSMenu *options = [menu_ itemWithTag:8600].submenu;
  if (!options) {
    const BOOL ja = [NSBundle.mainBundle.preferredLocalizations.firstObject hasPrefix:@"ja"] ||
                    [NSBundle.mainBundle.preferredLocalizations.firstObject isEqualToString:@"Japanese"];
    NSString *title = ja ? @"変換オプション" : @"Conversion Options";
    NSMenuItem *parent = [menu_ insertItemWithTitle:title action:NULL keyEquivalent:@"" atIndex:0];
    parent.tag = 8600;
    options = [[NSMenu alloc] initWithTitle:title];
    parent.submenu = options;
    options.autoenablesItems = NO;
    auto add = [&](NSString *name, SEL action, NSInteger tag) {
      NSMenuItem *item = [options addItemWithTitle:name action:action keyEquivalent:@""];
      item.tag = tag;
      item.target = self;
    };
    add(ja ? @"高精度" : @"High Accuracy", @selector(hybridAccurate:), 8601);
    add(ja ? @"軽量（Mitsume）" : @"Lightweight (Mitsume)", @selector(hybridLight:), 8602);
    [options addItem:[NSMenuItem separatorItem]];
    add(ja ? @"ライブ変換" : @"Live Conversion", @selector(hybridLive:), 8603);
    add(@"MultiType", @selector(hybridMultiType:), 8604);
  }

  Config current;
  const bool loaded = mozcClient_ && mozcClient_->GetConfig(&current);
  const bool editable = loaded && [self hybridCanChangeOptions];
  const bool ai = current.kotori_lm_enabled();
  const bool light = current.asteria_ai_model() == Config::ASTERIA_AI_LIGHT;
  auto show = [&](NSInteger tag, bool checked, bool allowed) {
    NSMenuItem *item = [options itemWithTag:tag];
    item.state = loaded && checked ? NSControlStateValueOn : NSControlStateValueOff;
    item.enabled = editable && allowed;
  };
  show(8601, ai && !light, ai);
  show(8602, ai && light, ai);
  show(8603, current.kotori_live_conversion(), ai);
  show(8604, current.asteria_switchless(), current.preedit_method() == Config::ROMAN);
  return menu_;
}

// IMK may supply an NSDictionary rather than an NSMenuItem. Use separate
// selectors and read again at click time to preserve intervening settings.
- (void)hybridChangeOption:(NSInteger)tag {
  if (![self hybridCanChangeOptions]) return;
  Config current;
  if (!mozcClient_->GetConfig(&current)) { NSBeep(); return; }
  if (tag != 8604 && !current.kotori_lm_enabled()) return;
  if (tag == 8604 && current.preedit_method() != Config::ROMAN) return;
  switch (tag) {
    case 8601:
    case 8602: {
      const auto model = tag == 8602 ? Config::ASTERIA_AI_LIGHT : Config::ASTERIA_AI_ACCURATE;
      if (model == current.asteria_ai_model()) return;
      current.set_asteria_ai_model(model);
      break;
    }
    case 8603: current.set_kotori_live_conversion(!current.kotori_live_conversion()); break;
    case 8604: current.set_asteria_switchless(!current.asteria_switchless()); break;
    default: return;
  }
  if (!mozcClient_->SetConfig(current)) { NSBeep(); return; }
  if (tag == 8601 || tag == 8602) mozcClient_->Reload();
  if (tag == 8604) mozc::mac::AsteriaMultiType::SetConfig(current);
}

- (IBAction)hybridAccurate:(id)sender { [self hybridChangeOption:8601]; }
- (IBAction)hybridLight:(id)sender { [self hybridChangeOption:8602]; }
- (IBAction)hybridLive:(id)sender { [self hybridChangeOption:8603]; }
- (IBAction)hybridMultiType:(id)sender { [self hybridChangeOption:8604]; }'''


TESTS = r'''TEST_F(MozcImkInputControllerTest, HybridSelectionMenuRespectsClientExclusions) {
  for (NSString *app in @[ @"com.microsoft.Word", @"com.microsoft.Excel", @"com.apple.TextEdit" ]) {
    ResetClientBundleIdentifier(app);
    NSMenu *menu = [controller_ menu];
    NSMenuItem *again = [menu addItemWithTitle:@"R" action:@selector(reconversionClicked:)
                                keyEquivalent:@""];
    NSMenuItem *proof = [menu addItemWithTitle:@"P" action:@selector(hybridProofreadClicked:)
                                keyEquivalent:@""];
    [controller_ menu];
    const bool allowed = [app isEqualToString:@"com.apple.TextEdit"];
    EXPECT_EQ(again.isEnabled, allowed);
    EXPECT_EQ(proof.isEnabled, allowed);
  }
}

TEST_F(MozcImkInputControllerTest, HybridOptionsSaveFreshSettings) {
  config::Config stored;
  stored.set_preedit_method(config::Config::ROMAN);
  stored.set_kotori_lm_enabled(true);
  EXPECT_CALL(*mock_mozc_client_, GetConfig(NotNull()))
      .WillRepeatedly([&](config::Config *out) { *out = stored; return true; });
  EXPECT_CALL(*mock_mozc_client_, SetConfig(_)).Times(4)
      .WillRepeatedly([&](const config::Config &value) { stored = value; return true; });
  EXPECT_CALL(*mock_mozc_client_, Reload()).Times(2).WillRepeatedly(Return(true));
  NSMenu *menu = [controller_ menu];
  NSMenu *options = [menu itemWithTag:8600].submenu;
  ASSERT_TRUE(options != nil);
  EXPECT_EQ([options itemWithTag:8601].state, NSControlStateValueOn);
  stored.set_asteria_think_preset(8);  // Settings window changed after opening menu.
  [controller_ hybridLight:@{}];
  EXPECT_EQ(stored.asteria_ai_model(), config::Config::ASTERIA_AI_LIGHT);
  EXPECT_EQ(stored.asteria_think_preset(), 8);
  EXPECT_TRUE([controller_ menu] == menu);
  EXPECT_EQ([options itemWithTag:8602].state, NSControlStateValueOn);
  [controller_ hybridLight:nil];  // Same selection must not trigger a reload.
  [controller_ hybridLive:@{}];
  EXPECT_TRUE(stored.kotori_live_conversion());
  [controller_ hybridMultiType:@{}];
  EXPECT_TRUE(stored.asteria_switchless());
  [controller_ hybridAccurate:@{}];
  EXPECT_EQ(stored.asteria_ai_model(), config::Config::ASTERIA_AI_ACCURATE);
  stored.set_preedit_method(config::Config::KANA);
  stored.set_kotori_lm_enabled(false);
  [controller_ menu];
  EXPECT_FALSE([options itemWithTag:8604].enabled);
  EXPECT_FALSE([options itemWithTag:8602].enabled);
  [controller_ hybridMultiType:nil];
  [controller_ hybridLight:nil];
  mozc::mac::AsteriaMultiType::SetConfig(config::Config());
}

TEST_F(MozcImkInputControllerTest, HybridOptionsLeaveMarkedTextUntouched) {
  EXPECT_CALL(*mock_mozc_client_, SetConfig(_)).Times(0);
  EXPECT_CALL(*mock_mozc_client_, Reload()).Times(0);
  const auto pending = AsteriaComposing("にほんご", 0);
  [controller_ updateComposedString:&pending.preedit()];
  [controller_ hybridLight:@{}];
  [controller_ hybridLive:nil];
  [controller_ hybridMultiType:nil];
  EXPECT_TRUE([[[controller_ composedString:nil] string] isEqualToString:@"にほんご"]);
}

'''


# SwiftUI already reloads before patching the fields it changed. The fallback
# Qt dialog saves a snapshot, so reconcile its three input-menu fields too.
MERGE = '''  config::Config current;
  if (!GetConfig(&current)) {
    QMessageBox::critical(this, windowTitle(), tr("Failed to get current config values."));
    return false;
  }
  if (config.asteria_ai_model() == base_config_.asteria_ai_model()) {
    config.set_asteria_ai_model(current.asteria_ai_model());
    config.set_asteria_accurate_on_integrated_gpu(current.asteria_accurate_on_integrated_gpu());
  }
  if (config.kotori_live_conversion() == base_config_.kotori_live_conversion()) {
    config.set_kotori_live_conversion(current.kotori_live_conversion());
  }
  if (config.asteria_switchless() == base_config_.asteria_switchless()) {
    config.set_asteria_switchless(current.asteria_switchless());
  }
  config.set_asteria_mac_dictionary_on_startup(current.asteria_mac_dictionary_on_startup());
'''


def apply(src: Path) -> None:
    base = src / "mac/mozc_imk_input_controller"
    entries = [
        (".h", "- (IBAction)configClicked:(id)sender;", None),
        (".mm", "- (NSMenu *)menu {\n  return menu_;\n}", MENU),
        ("_test.mm", "commands::Output AsteriaCommitted(const std::string &text) {", None),
    ]
    pending = {}
    for suffix, anchor, replacement in entries:
        path = Path(str(base) + suffix)
        text = path.read_text(encoding="utf-8")
        if text.count(anchor) != 1 or "hybridLight:" in text:
            raise SystemExit(f"Unexpected menu patch source in {path}")
        if replacement is None:
            replacement = anchor + "\n" + DECLARATIONS if suffix == ".h" else TESTS + anchor
        pending[path] = text.replace(anchor, replacement)
    dialog = src / "gui/config_dialog/config_dialog.cc"
    text = dialog.read_text()
    anchor = "  // Kotori: サーバーの保存成功を確認するまで、適用済み表示や終了を行わない。"
    saved = "  base_config_ = config;\n  if (kotoriSupportReminderCheckBox_"
    if text.count(anchor) != 1 or text.count(saved) != 1:
        raise SystemExit("Unexpected Qt settings revision")
    pending[dialog] = text.replace(anchor, MERGE + anchor).replace(saved,
        "  asteriaAiModelComboBox_->setCurrentIndex(static_cast<int>(config.asteria_ai_model()));\n"
        "  kotoriLiveConversionCheckBox_->setChecked(config.kotori_live_conversion());\n" + saved)
    for path, text in pending.items():
        path.write_text(text, encoding="utf-8")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit("usage: menu.py UPSTREAM_ROOT MOZC_SRC")
    apply(Path(sys.argv[2]))
