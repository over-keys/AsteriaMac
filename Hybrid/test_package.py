#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-only
"""Exercise the patched authorization paths with no real OS or file operations."""
from pathlib import Path
import subprocess
import sys
import tempfile


STUBS = r"""
#include <cassert>
using AuthorizationRef = int*;
using AuthorizationFlags = int;
using OSStatus = int;
struct AuthorizationItem { int name, length; void* value; int flags; };
struct AuthorizationRights { int count; AuthorizationItem* items; };
constexpr int errAuthorizationSuccess=0, errAuthorizationCanceled=-60006;
constexpr int kAuthorizationFlagDefaults=0, kAuthorizationEmptyEnvironment=0,
              kAuthorizationRightExecute=1, kAuthorizationFlagInteractionAllowed=2,
              kAuthorizationFlagPreAuthorize=4, kAuthorizationFlagExtendRights=8;
int createStatus, rightsStatus, copies, frees, errors, removals;
int AuthorizationCreate(void*, int, int, AuthorizationRef* out) {
  assert(*out == nullptr);
  if (!createStatus) *out = &copies;
  return createStatus;
}
int AuthorizationCopyRights(AuthorizationRef ref, AuthorizationRights* rights, void*, int, void*) {
  assert(ref == &copies && rights->count == 1);
  ++copies;
  return rightsStatus;
}
void AuthorizationFree(AuthorizationRef ref, int) { assert(ref == &copies); ++frees; }
namespace mozc::MacUtil {
void RemovePrelauncherLoginItem() { ++removals; }
}
"""

TESTS = r"""
}
int main() {
  createStatus = -1;
  attempt();
  assert(errors == 1 && !copies && !frees && !removals);
  createStatus = 0;
  rightsStatus = errAuthorizationCanceled;
  attempt();
  assert(errors == 1 && copies == 1 && frees == 1 && !removals);
  rightsStatus = -2;
  attempt();
  assert(errors == 2 && copies == 2 && frees == 2 && !removals);
  rightsStatus = 0;
  attempt();
  assert(errors == 2 && copies == 3 && frees == 2 && removals == 1);
}
"""


def check(src):
    code = (src / "mac/Uninstaller/Uninstaller.mm").read_text()
    auth = code[code.index("bool GetPrivilegeRights("):code.index("bool OpenUninstallSurvey()")]
    caller = code.split("+ (void)doUninstall:(DialogsController *)dialogs {", 1)[1].split("#ifdef", 1)[0]
    caller = caller.replace("[dialogs reportAuthError];", "++errors;")
    with tempfile.TemporaryDirectory() as directory:
        test = Path(directory) / "auth"
        subprocess.run(["c++", "-std=c++17", "-x", "c++", "-", "-o", str(test)],
                       input=STUBS + auth + "void attempt() {" + caller + TESTS,
                       text=True, check=True)
        subprocess.run([str(test)], check=True)
    print("Uninstaller authorization: 4 cases passed")


if __name__ == "__main__":
    check(Path(sys.argv[1]))
