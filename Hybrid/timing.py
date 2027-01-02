#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Drive the two time-sensitive adaptive-read tests without host scheduling jitter.

Only the test double reports a scripted duration. Production measurement,
thresholds, real calls to the mock text client and assertions are unchanged.
"""
from pathlib import Path
import sys

CONTROLLER = '''#include <chrono>

@interface MozcImkInputController (ReadTimingForTests)
- (void)asteriaNoteReadTime:(std::chrono::steady_clock::duration)elapsed;
@end

@interface HybridTimedController : MozcImkInputController
@property(nonatomic, strong) NSNumber *simulatedSeconds;
@end

@implementation HybridTimedController
- (void)asteriaNoteReadTime:(std::chrono::steady_clock::duration)elapsed {
  if (self.simulatedSeconds != nil) {
    elapsed = std::chrono::duration_cast<std::chrono::steady_clock::duration>(
        std::chrono::duration<double>(self.simulatedSeconds.doubleValue));
  }
  [super asteriaNoteReadTime:elapsed];
}
@end

'''


def text_area_clock(mac):
    # A 40 ms sleep on a busy runner can exceed the 100 ms "very slow"
    # boundary. Compile the same implementation against a deterministic
    # clock only in the small text-area test. The shipping library is intact.
    build = mac / "BUILD.bazel"
    old = '''    srcs = ["asteria_text_area_test.cc"],
    deps = [
        ":asteria_text_area",'''
    new = '''    srcs = [
        "asteria_text_area_test.cc",
        "asteria_text_area_test_clock.cc",
        "asteria_text_area.h",
    ],
    deps = ['''
    rules = build.read_text()
    assert rules.count(old) == 1
    build.write_text(rules.replace(old, new))

    source = (mac / "asteria_text_area.cc").read_text()
    clock = "std::chrono::steady_clock::now()"
    assert source.count(clock) == 2
    source = source.replace("namespace mac {", """namespace mac {
extern std::chrono::steady_clock::time_point test_now;""", 1)
    (mac / "asteria_text_area_test_clock.cc").write_text(source.replace(clock, "test_now"))

    test = mac / "asteria_text_area_test.cc"
    text = test.read_text()
    assert text.count("absl::SleepFor(delay_);") == 1
    text = text.replace('#include <functional>', '#include <chrono>\n#include <functional>')
    text = text.replace("namespace mac {", """namespace mac {
std::chrono::steady_clock::time_point test_now{};""", 1)
    text = text.replace("absl::SleepFor(delay_);",
                        "test_now += std::chrono::milliseconds(absl::ToInt64Milliseconds(delay_));")
    very_slow = """
TEST(AsteriaTextAreaTest, VerySlowAppWaitsLongerBeforeRetry) {
  FakeApp app(10, 0);
  app.delay_ = absl::Milliseconds(110);
  AsteriaTextArea area;
  area.Measure(5, 30, app.Reader());
  EXPECT_EQ(app.TakeAsked(), (std::vector<int>{5}));
  app.delay_ = absl::ZeroDuration();
  for (int length = 31; length <= 230; ++length) {
    EXPECT_FALSE(area.Update(5, length, app.Reader()));
  }
  EXPECT_TRUE(app.TakeAsked().empty());
  EXPECT_TRUE(area.Update(5, 231, app.Reader()));
  EXPECT_FALSE(app.TakeAsked().empty());
  EXPECT_GT(area.lines()->bottom, app.Line(5).bottom);
}
"""
    anchor = "TEST(AsteriaTextAreaTest, SlowAppIsAskedOnce) {"
    assert text.count(anchor) == 1
    test.write_text(text.replace(anchor, very_slow + "\n" + anchor))


def patch(src):
    text_area_clock(src / "mac")
    path = src / "mac/mozc_imk_input_controller_test.mm"
    text = path.read_text()
    assertions = [line for line in text.splitlines() if 'EXPECT_' in line or 'ASSERT_' in line]
    anchor = '@interface MockIMKServer : NSObject <ServerCallback> {'
    alloc = 'controller_ = [[MozcImkInputController alloc]'
    assert text.count(anchor) == text.count(alloc) == 1
    assert text.count('mock_client_.readDelay = ') == 3
    text = text.replace(anchor, CONTROLLER + anchor).replace(alloc, 'controller_ = [[HybridTimedController alloc]')
    for delay in ('0.02', '0', '0.12'):
        line = f'mock_client_.readDelay = {delay};'
        assert text.count(line) == 1
        text = text.replace(line, f'[(HybridTimedController *)controller_ setSimulatedSeconds:@({delay})];')
    assert assertions == [line for line in text.splitlines() if 'EXPECT_' in line or 'ASSERT_' in line]
    path.write_text(text)

    # The first AppKit event on a newly booted runner can consume the full
    # 80 ms before the run loop dispatches openNext. Wait for an observable
    # response, never a particular expected spelling. The delay-specific
    # tests drive reconversionClicked: directly and retain their own clocks.
    proof = src / "mac/asteria_proofread_test.mm"
    old = """  void Start() {
    [controller_ reconversionClicked:nil];
    Wait();
  }"""
    new = """  void Start() {
    [controller_ reconversionClicked:nil];
    Wait();
    // For a client that ignores the range, the first marked text is an
    // intermediate state. Wait for the subsequent recovery notification.
    for (int i = 0; i < 180 && Notice().empty() &&
         (client_.ignoresRange || Marked().empty()); ++i) {
      Wait(0.02);
    }
  }"""
    text = proof.read_text()
    assert text.count(old) == 1
    proof.write_text(text.replace(old, new))


if __name__ == "__main__":
    patch(Path(sys.argv[1]))
