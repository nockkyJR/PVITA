"""Build Return to Launcher's plugin (third_party/Vita-Return-to-Launcher, upstream v1.2.0, MIT,
jimbob4000) with one change: a launcher may end its process a moment after it left the front.

Upstream counts a launch only when the launcher (Vita Home) has left the front and its process has
ended in the same 200 ms poll. On a test Vita a PSP game started from Vita Home (through
RETROLNCR) once showed "front: VHOM00001 -> none (alive)" and nothing after it: Vita Home's process
ended just after that poll, the plugin never armed, and closing the game left the user on
LiveArea. This build remembers a launcher that left the front still alive for LEFT_ALIVE_MS
(2000 ms); if its process ends in that time, the launch is handled as upstream handles one that
ended in the poll (the kernel plugin's launch request check still tells a launch from a quit).
A second change (ADR_LEFT_HIDE_MS): an Adrenaline game (PSP, PS1: its title's data/boot.bin starts
"ABB\0", or Adrenaline itself) that leaves the front while alive, with no PS press seen in the
second before, is most likely quitting from Adrenaline's own menu (Exit PspEmu, PS Button Mode
Menu): LiveArea is hidden at once, for up to ADR_LEFT_HIDE_MS (3000 ms), instead of only once the
process has ended. If the process ends, the usual "game closed" hide takes over; if not (Adrenaline's
Go To LiveArea Screen), LiveArea shows after that time. The skip button held keeps LiveArea.
A third change, in the kernel plugin (KPATCHES): Adrenaline's Exit gives up the screen a while
before its process ends, so LiveArea drew before either hide above. SceShell draws nothing on its
layer while a game is in front: its first frame after the watched Adrenaline game stopped drawing
(50 ms to 1.5 s before, no PS press in the second before) is hidden at once, as when the process
ends. From this change the kernel plugin is built and installed too
(dist/return-to-launcher/return-to-launcher-hide-livearea.skprx).
A fourth change (both plugins): while a launcher (Vita Home) is in front, one PS press does nothing
and two within PS_DOUBLE_MS (500 ms) open LiveArea; holding PS is still the quick menu.
A fifth change (both plugins): Quit in the PS menu closes RetroArch with its own quit button
(L2, again each second) so it saves its state, and kills it only if it is still running 6 s later.
A sixth change (plugin): a full log (LOG_MAX, 64 KB) goes on in a new log.txt, the full one kept as
log.old.txt, instead of logging nothing more until the next boot (a long run of unattended tests
filled it in a day).
A seventh change (plugin): a launcher that asked to launch an app and exited, after which no new
process was created within LAUNCH_FAIL_MS (6000 ms) and no game came to the front, is opened again
(once a minute at most: LAUNCH_FAIL_GAP_MS), instead of leaving the user on LiveArea: the launch
failed. It needs the kernel plugin's word that no process started (hide-livearea still on, no
button or touch: those stop it and keep LiveArea); the launch's URI is never tried again.
Everything else is upstream's.

The patches go to a copy (build/rtl/src); third_party/ stays as upstream. Upstream's Makefiles
need make; this runs the same steps directly with the VitaSDK in toolchain/vitasdk, with
-std=gnu17 (GCC 15 defaults to C23, where taiHEN's TAI_CONTINUE cast no longer compiles).
Upstream's host test (plugin/test, `cc`) needs a host C compiler, which this PC does not have.

    python -I tools/build_rtl.py              ->  dist/return-to-launcher/return-to-launcher.suprx
    python -I tools/build_rtl.py --upstream   ->  the same, without the patches (to compare)
"""
import hashlib
import os
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "third_party" / "Vita-Return-to-Launcher"
SDK = ROOT / "toolchain" / "vitasdk"
BIN = SDK / "bin"
OUT = ROOT / "build" / "rtl"
DIST = ROOT / "dist" / "return-to-launcher"

STD = "-std=gnu17"
KERNEL_CFLAGS = [STD, "-Wl,-q", "-Wall", "-Wextra", "-O2", "-nostartfiles", "-nostdlib", "-mgeneral-regs-only"]
KERNEL_LIBS = ["taihenForKernel_stub", "taihenModuleUtils_stub", "SceThreadmgrForDriver_stub",
               "SceSysclibForDriver_stub", "SceCtrlForDriver_stub", "SceProcEventForDriver_stub",
               "SceSysmemForDriver_stub", "SceRegMgrForDriver_stub", "gcc"]
USER_CFLAGS = [STD, "-Wl,-q", "-Wall", "-Wextra", "-O2", "-nostartfiles", "-nostdlib"]
USER_LIBS = ["RtlHideLiveArea_stub_weak", "SceVshBridge_stub", "SceAppMgr_stub", "SceCtrl_stub",
             "SceTouch_stub", "SceIofilemgr_stub", "SceLibKernel_stub", "SceKernelThreadMgr_stub",
             "SceProcessmgr_stub", "taihen_stub", "SceSysmem_stub", "SceRegistryMgr_stub",
             "SceKernelModulemgr_stub", "gcc"]

NOTE = ("Vita Home build: a launcher may end up to LEFT_ALIVE_MS (2000 ms) after leaving the front; "
        "an Adrenaline game leaving the front unasked is hidden for ADR_LEFT_HIDE_MS (3000 ms)")

PATCHES = [  # (file under plugin/, upstream text, replacement)
    ("main.c",
     "#define CHAIN_LEFT_MS    1500\n",
     "#define CHAIN_LEFT_MS    1500\n"
     "/* Vita Home build: how long a launcher that left the front alive may take to end */\n"
     "#define LEFT_ALIVE_MS    2000\n"),
    ("main.c",
     "  SceUInt64 t_cand;\n} st;",
     "  SceUInt64 t_cand;\n"
     "  SceUID left_pid;      /* Vita Home build: a launcher that left the front alive, */\n"
     "  char left_name[16];   /* watched for LEFT_ALIVE_MS for its process to end */\n"
     "  SceUInt64 t_left_alive;\n} st;"),
    ("main.c",
     "    /* A launcher left the front and its process ended in the same poll:\n"
     "     * it exited itself while in front (as it does when it starts a game). */\n"
     "    if (st.prev.name[0] && tid_in(cfg.launchers, cfg.nlaunchers, st.prev.name) &&\n"
     "        sceClibStrncmp(f->name, st.prev.name, 16) != 0 &&\n"
     "        !proc_alive(st.prev.pid, st.prev.name)) {\n"
     "      sceClibMemcpy(st.cand.id, st.prev.name, 9);\n"
     "      st.cand.id[9] = 0;\n"
     "      st.t_cand = t;\n"
     '      log_line("%s exited while in front", st.cand.id);\n'
     '      hide_show(RTL_HIDE_MAX_MS, st.prev.pid, "a launcher is starting a game");\n',
     "    /* Vita Home build: a launcher can leave the front a moment before its\n"
     "     * process has ended, and upstream looks only in that one poll. One that\n"
     "     * left alive is watched for LEFT_ALIVE_MS: if its process ends in that\n"
     "     * time, it counts as having exited in front (the launch request check\n"
     "     * below still tells a launch from a quit). */\n"
     "    int late = 0;\n"
     "    if (st.left_pid) {\n"
     "      if (sceClibStrncmp(f->name, st.left_name, 16) == 0 || elapsed(st.t_left_alive) > LEFT_ALIVE_MS)\n"
     "        st.left_pid = 0;\n"
     "      else if (!proc_alive(st.left_pid, st.left_name))\n"
     "        late = 1;\n"
     "    }\n"
     "    int left = st.prev.name[0] && tid_in(cfg.launchers, cfg.nlaunchers, st.prev.name) &&\n"
     "               sceClibStrncmp(f->name, st.prev.name, 16) != 0;\n"
     "    int left_alive = left && proc_alive(st.prev.pid, st.prev.name);\n"
     "    if (left_alive && !late) {\n"
     "      st.left_pid = st.prev.pid;\n"
     "      sceClibMemcpy(st.left_name, st.prev.name, 16);\n"
     "      st.t_left_alive = t;\n"
     "    }\n"
     "    /* A launcher left the front and its process ended in the same poll:\n"
     "     * it exited itself while in front (as it does when it starts a game). */\n"
     "    if (late || (left && !left_alive)) {\n"
     "      SceUID who_pid = late ? st.left_pid : st.prev.pid;\n"
     "      sceClibMemcpy(st.cand.id, late ? st.left_name : st.prev.name, 9);\n"
     "      st.cand.id[9] = 0;\n"
     "      st.t_cand = t;\n"
     "      if (late)\n"
     '        log_line("%s exited %u ms after leaving the front", st.cand.id,\n'
     "                 (unsigned)elapsed(st.t_left_alive));\n"
     "      else\n"
     '        log_line("%s exited while in front", st.cand.id);\n'
     "      st.left_pid = 0;\n"
     '      hide_show(RTL_HIDE_MAX_MS, who_pid, "a launcher is starting a game");\n'),
    ("main.c",
     '  log_line("ReturnToLauncher %s started", RTL_VERSION);\n',
     '  log_line("ReturnToLauncher %s started", RTL_VERSION);\n'
     f'  log_line("{NOTE}");\n'),
    ("main.c",
     "#define INPUT_GRACE_MS   400\n",
     "#define INPUT_GRACE_MS   400\n"
     "/* Vita Home build: an Adrenaline game that leaves the front alive with no PS\n"
     " * press in the ADR_PS_RECENT_MS before is most likely quitting from\n"
     " * Adrenaline's own menu: LiveArea is hidden at once, for up to this long. */\n"
     "#define ADR_LEFT_HIDE_MS 3000\n"
     "#define ADR_PS_RECENT_MS 1000\n"
     "static SceUInt64 adr_ps_t; /* when the worker last saw a PS press (PS lock) */\n"),
    ("main.c",
     "  int stay;             /* LiveArea was chosen in the PS menu: no return */\n",
     "  int stay;             /* LiveArea was chosen in the PS menu: no return */\n"
     "  int trk_adr;          /* Vita Home build: the tracked title runs Adrenaline */\n"),
    ("main.c",
     "  st.t_left = 0;\n"
     '  log_line("tracking %s pid=0x%X", st.trk.id, (unsigned)st.trk_pid);\n'
     "}\n",
     "  st.t_left = 0;\n"
     '  log_line("tracking %s pid=0x%X", st.trk.id, (unsigned)st.trk_pid);\n'
     "  /* Vita Home build: Adrenaline itself, or a title whose data/boot.bin is an\n"
     "   * Adrenaline Bubble Manager one (a bubble, RetroFlow's RETROLNCR) */\n"
     "  st.trk_adr = sceClibStrncmp(st.trk.id, \"PSPEMUCFW\", 10) == 0;\n"
     "  if (!st.trk_adr) {\n"
     "    char path[40], head[8];\n"
     "    int n = 0;\n"
     '    sceClibMemcpy(path, "ux0:app/", 8);\n'
     "    n = 8;\n"
     "    for (int i = 0; i < 9 && st.trk.id[i]; i++)\n"
     "      path[n++] = st.trk.id[i];\n"
     '    sceClibMemcpy(path + n, "/data/boot.bin", 15);\n'
     "    int len = read_text(path, head, sizeof(head));\n"
     "    st.trk_adr = len >= 4 && head[0] == 'A' && head[1] == 'B' && head[2] == 'B' && head[3] == 0;\n"
     "  }\n"
     "  if (st.trk_adr)\n"
     '    log_line("%s runs Adrenaline: leaving the front unasked hides LiveArea", st.trk.id);\n'
     "}\n"),
    ("main.c",
     "    psl.presses_logged = pr;\n",
     "    psl.presses_logged = pr;\n"
     "    adr_ps_t = now_ms();\n"),
    ("main.c",
     "    if (proc_alive(st.trk_pid, st.trk.id)) {\n"
     "      int in_front = (f->pid == st.trk_pid);\n",
     "    /* Vita Home build: an Adrenaline game left the front with no PS press\n"
     "     * just before: most likely Exit from Adrenaline's own menu. LiveArea\n"
     "     * would show until the process has ended: hide it now (the usual\n"
     "     * \"game closed\" hide takes over when it ends). Before proc_alive,\n"
     "     * which stalls (1.6 s seen) while Adrenaline's process is ending. */\n"
     "    if (st.trk_adr && st.trk_in_front && f->pid != st.trk_pid && !st.stay &&\n"
     "        !(cfg.skip_button && (in->held & cfg.skip_button))) {\n"
     "      SceUInt64 nw = now_ms();\n"
     "      if (adr_ps_t && nw - adr_ps_t < ADR_PS_RECENT_MS)\n"
     '        log_line("%s left the front just after a PS press: LiveArea shown", st.trk.id);\n'
     "      else\n"
     "        hide_show(ADR_LEFT_HIDE_MS, st.trk_pid, \"an Adrenaline game left the front unasked\");\n"
     "    }\n"
     "    if (proc_alive(st.trk_pid, st.trk.id)) {\n"
     "      int in_front = (f->pid == st.trk_pid);\n"),
    # the user plugin logs the kernel plugin's early Adrenaline hide (KPATCHES)
    ("main.c",
     "  int an = hide.ver >= RTL_MENU_PSLOCK_VER ? rtlMenuInfo(17) : 0;",
     "  {\n"
     "    static int ax_seen;\n"
     "    int ax = hide.ver >= RTL_MENU_PSLOCK_VER ? rtlMenuInfo(19) : -1;\n"
     "    if (ax > ax_seen)\n"
     '      log_line("hide-livearea: LiveArea hidden at its first frame, %d ms after the Adrenaline game last drew",\n'
     "               rtlMenuInfo(20));\n"
     "    if (ax >= 0)\n"
     "      ax_seen = ax;\n"
     "  }\n"
     "  int an = hide.ver >= RTL_MENU_PSLOCK_VER ? rtlMenuInfo(17) : 0;"),
]

# Patches to the kernel plugin (hide-livearea/), built and installed since this change.
KPATCHES = [
    ("main.c",
     "static volatile int created_ms;      /* first new process after it: ms + 1 */\n",
     "static volatile int created_ms;      /* first new process after it: ms + 1 */\n"
     "/* Vita Home build: Adrenaline's Exit PspEmu (ScePspemuErrorExit) gives up\n"
     " * the screen a while before its process ends, and LiveArea draws in that\n"
     " * time. SceShell draws nothing on its layer while a game is in front, so\n"
     " * its first frame after the watched Adrenaline game stopped drawing (and\n"
     " * no PS press just before) is LiveArea coming: that frame and the rest are\n"
     " * hidden as when the process ends (start(watch_ms)), once per stop. */\n"
     "#define ADR_GAP_MIN_US    (50 * 1000)   /* the game drew no frame for this long */\n"
     "#define ADR_GAP_MAX_US    (1500 * 1000) /* nor longer: not after a standby */\n"
     "#define ADR_PS_RECENT_US  (1000 * 1000) /* PS held within this: LiveArea was asked for */\n"
     "#define ADR_HIDE_MS       3500\n"
     "static volatile SceUID adr_pid;        /* watch_pid, when it runs Adrenaline */\n"
     "static volatile SceUID adr_fired_pid;  /* hid for it; again once it has drawn */\n"
     "static volatile SceUInt64 adr_fired_t, adr_ps_t;\n"
     "static volatile int adr_n, adr_gap_ms;\n"),
    ("menu.c",
     "    case 18: r = ig_adr_last; break;\n",
     "    case 18: r = ig_adr_last; break;\n"
     "    case 19: r = adr_n; break;      /* Vita Home build */\n"
     "    case 20: r = adr_gap_ms; break;\n"),
    ("main.c",
     "  if (menu_frame(head, index, p, &mp))\n    return mp;\n",
     "  if (menu_frame(head, index, p, &mp))\n    return mp;\n"
     "  if (!on && index == SHELL_LAYER && p) { /* Vita Home build: see ADR_GAP_MIN_US */\n"
     "    SceUID a = adr_pid;\n"
     "    if (a && a != adr_fired_pid && app_last_pid == a && ksceKernelGetProcessId() == shell_pid) {\n"
     "      SceUInt64 t = now_us(), last = app_last_t;\n"
     "      if (t > last && t - last >= ADR_GAP_MIN_US && t - last <= ADR_GAP_MAX_US &&\n"
     "          t - adr_ps_t > ADR_PS_RECENT_US) {\n"
     "        adr_fired_pid = a;\n"
     "        adr_fired_t = t;\n"
     "        adr_gap_ms = (int)((unsigned)(t - last) / 1000);\n"
     "        adr_n++;\n"
     "        start(watch_ms ? watch_ms : ADR_HIDE_MS, a);\n"
     "      }\n"
     "    }\n"
     "  }\n"),
    ("main.c",
     "  while (!stopping) {\n",
     "  while (!stopping) {\n"
     "    { /* Vita Home build: PS presses and the watched Adrenaline game, for rtl_frame_pick */\n"
     "      SceCtrlData pd;\n"
     "      memset(&pd, 0, sizeof(pd));\n"
     "      if (ksceCtrlPeekBufferPositive(0, &pd, 1) > 0 && (pd.buttons & SCE_CTRL_PSBUTTON))\n"
     "        adr_ps_t = now_us();\n"
     "      SceUID w = watch_pid;\n"
     "      adr_pid = w && ig_is_adr(w) ? w : 0;\n"
     "      SceUID f = adr_fired_pid;\n"
     "      if (f && app_last_pid == f && app_last_t > adr_fired_t + 200 * 1000)\n"
     "        adr_fired_pid = 0; /* it draws again (back from LiveArea): armed again */\n"
     "    }\n"),
]


# Vita Home build: in a launcher (Vita Home), one PS press does nothing and two quick ones open
# LiveArea. SceShell's PS lock (type 0x800, as for the PS menu) is held while a launcher is in
# front; its PS-press events (mode 21) are timed in SceShell's thread, and at the second press
# within PS_DOUBLE_MS the worker lets go of the lock and the kernel plugin presses PS once
# (rtlPsPress). Holding PS is still the quick menu. Locked again once the launcher is back in front.
PATCHES += [
    ("main.c",
     "  volatile int presses, odd, odd_mode, odd_type, odd_result;\n",
     "  volatile int presses, odd, odd_mode, odd_type, odd_result;\n"
     "  /* Vita Home build: the launcher's double PS press */\n"
     "  volatile SceUInt64 l_t1;   /* the first press of a pair, 0: none */\n"
     "  volatile int l_dbl;        /* double presses seen (SceShell's thread) */\n"
     "  int l_dbl_seen, l_on, l_hold, l_fails;\n"
     "  SceUID l_pid;\n"),
    ("main.c",
     "  if (mode == 21) { /* a PS press while locked */\n"
     "    psl.presses++;\n",
     "  if (mode == 21) { /* a PS press while locked */\n"
     "    psl.presses++;\n"
     "    SceUInt64 t = sceKernelGetProcessTimeWide();\n"
     "    if (psl.l_t1 && t - psl.l_t1 <= PS_DOUBLE_MS * 1000ull) {\n"
     "      psl.l_t1 = 0;\n"
     "      psl.l_dbl++;\n"
     "    } else {\n"
     "      psl.l_t1 = t;\n"
     "    }\n"),
    ("main.c",
     "#define PSL_TYPE 0x800\n",
     "#define PSL_TYPE 0x800\n"
     "#define PS_DOUBLE_MS 500 /* Vita Home build: the second PS press of a pair, at most this late */\n"),
    ("main.c",
     "  int in_front = st.state == ARMED && st.trk_pid && f->pid == st.trk_pid;\n",
     "  { /* Vita Home build: a launcher in front: one PS press nothing, two quick ones LiveArea */\n"
     "    int in_l = cfg.enabled && f->pid && f->name[0] && tid_in(cfg.launchers, cfg.nlaunchers, f->name);\n"
     "    if (psl.l_hold && (!in_l || f->pid != psl.l_pid))\n"
     "      psl.l_hold = 0; /* left the front: locked again next time it is in front */\n"
     "    if (in_l && f->pid != psl.l_pid) {\n"
     "      psl.l_fails = 0;\n"
     "      if (psl.l_on) { /* another launcher process: lock afresh */\n"
     "        psl.unlock(PSL_TYPE);\n"
     "        psl.l_on = psl.locked = 0;\n"
     "      }\n"
     "    }\n"
     "    if (in_l && !psl.l_hold) {\n"
     "      if (!psl.l_on && !psl.locked && psl.l_fails < 3) {\n"
     "        int r = psl.lock(PSL_TYPE);\n"
     "        if (r < 0) {\n"
     "          psl.l_fails++;\n"
     "          log_line(\"PS double: lock refused 0x%08X\", (unsigned)r);\n"
     "        } else {\n"
     "          psl.l_on = psl.locked = 1;\n"
     "          psl.pid = psl.l_pid = f->pid;\n"
     "          psl.l_t1 = 0;\n"
     "          psl.l_dbl_seen = psl.l_dbl;\n"
     "          log_line(\"PS double: on for %s\", f->name);\n"
     "        }\n"
     "      } else if (psl.l_on && psl.l_dbl != psl.l_dbl_seen) {\n"
     "        psl.l_dbl_seen = psl.l_dbl;\n"
     "        int ru = psl.unlock(PSL_TYPE);\n"
     "        psl.l_on = psl.locked = 0;\n"
     "        psl.l_hold = 1;\n"
     "        sceKernelDelayThread(60 * 1000); /* the lock let go before our press */\n"
     "        int rp = rtlPsPress();\n"
     "        log_line(\"PS double: LiveArea (unlock 0x%08X, press 0x%08X)\", (unsigned)ru, (unsigned)rp);\n"
     "      }\n"
     "      psl.l_pid = f->pid;\n"
     "      return;\n"
     "    }\n"
     "    if (psl.l_on) {\n"
     "      int ru = psl.unlock(PSL_TYPE);\n"
     "      psl.l_on = psl.locked = 0;\n"
     "      log_line(\"PS double: off (launcher not in front) -> 0x%08X\", (unsigned)ru);\n"
     "    }\n"
     "    if (!in_l)\n"
     "      psl.l_pid = 0;\n"
     "  }\n"
     "  int in_front = st.state == ARMED && st.trk_pid && f->pid == st.trk_pid;\n"),
]

# The kernel side of the launcher's double PS press: one PS press of our own, as Go to LiveArea does.
KPATCHES += [
    ("hide_livearea.h",
     "int rtlMenuPsLock(int on);\n",
     "int rtlMenuPsLock(int on);\n"
     "/* Vita Home build: press PS once (ksceCtrlSetButtonEmulation), for a launcher's double PS\n"
     " * press after the plugin let go of the PS lock. */\n"
     "int rtlPsPress(void);\n"),
    ("exports.yml",
     "        - rtlMenuPsLock\n",
     "        - rtlMenuPsLock\n"
     "        - rtlPsPress\n"),
    ("menu.c",
     "/* 0x010D: the plugin's worker sleeps here instead of a plain delay,\n",
     "/* Vita Home build: a PS press of our own, for a launcher's double PS press */\n"
     "int rtlPsPress(void) {\n"
     "  uint32_t state;\n"
     "  ENTER_SYSCALL(state);\n"
     "  int r = -1;\n"
     "  if (shell_pid && ksceKernelGetProcessId() == shell_pid) {\n"
     "    if (!ig_emul)\n"
     "      ig_lookup();\n"
     "    ig_skip_until = now_us() + 1500 * 1000;\n"
     "    r = ig_emul ? ig_emul(0, 0, 0, SCE_CTRL_PSBUTTON, 10) : -2;\n"
     "  }\n"
     "  EXIT_SYSCALL(state);\n"
     "  return r;\n"
     "}\n\n"
     "/* 0x010D: the plugin's worker sleeps here instead of a plain delay,\n"),
]


# A fifth change (both plugins): Quit in the PS menu closes RetroArch (RETROVITA) with its own quit
# button instead of killing it, so RetroArch writes its auto save state and the game's save
# (.srm) as it closes. The kernel plugin presses L2 for it (rtlPressButtons: L2 is not on a
# handheld Vita, so no game uses it; RetroArch's input_exit_emulator_btn is set to 12, L2, in
# ux0:data/retroarch/retroarch.cfg). The black screen is on as for any Quit. If RetroArch is
# still running SOFT_QUIT_MS (6000 ms) later, it is killed as before.
KPATCHES += [
    ("hide_livearea.h",
     "int rtlPsPress(void);\n",
     "int rtlPsPress(void);\n"
     "/* Vita Home build: press buttons for the game in front (ksceCtrlSetButtonEmulation), for\n"
     " * `samples` controller samples: RetroArch's quit button on Quit. */\n"
     "int rtlPressButtons(unsigned int buttons, int samples);\n"),
    ("exports.yml",
     "        - rtlPsPress\n",
     "        - rtlPsPress\n"
     "        - rtlPressButtons\n"),
    ("menu.c",
     "/* Vita Home build: a PS press of our own, for a launcher's double PS press */\n",
     "/* Vita Home build: buttons pressed for the game in front (RetroArch's quit button) */\n"
     "int rtlPressButtons(unsigned int buttons, int samples) {\n"
     "  uint32_t state;\n"
     "  ENTER_SYSCALL(state);\n"
     "  int r = -1;\n"
     "  if (shell_pid && ksceKernelGetProcessId() == shell_pid && samples > 0 && samples <= 120) {\n"
     "    if (!ig_emul)\n"
     "      ig_lookup();\n"
     "    r = ig_emul ? ig_emul(0, 0, buttons, buttons, (unsigned int)samples) : -2;\n"
     "  }\n"
     "  EXIT_SYSCALL(state);\n"
     "  return r;\n"
     "}\n\n"
     "/* Vita Home build: a PS press of our own, for a launcher's double PS press */\n"),
]
PATCHES += [
    ("main.c",
     "static void menu_step(void) {\n"
     "  if (hide.ver < RTL_MENU_VER)\n"
     "    return;\n",
     "/* Vita Home build: Quit closes RetroArch with its own quit button (L2), so it saves */\n"
     "#define SOFT_QUIT_MS 6000\n"
     "static SceUInt64 soft_quit_t; /* when L2 was first pressed for it; 0: none pending */\n"
     "static int soft_quit_n;       /* presses so far: once a second, as the game may still be waking from the menu */\n"
     "static int soft_quit_title(const char *id) { return sceClibStrncmp(id, \"RETROVITA\", 10) == 0; }\n"
     "static int quit_kill(void) {\n"
     "  return st.trk_appid ? sceAppMgrDestroyAppByAppId(st.trk_appid) : sceAppMgrDestroyAppByName(st.trk.id);\n"
     "}\n\n"
     "static void menu_step(void) {\n"
     "  if (hide.ver < RTL_MENU_VER)\n"
     "    return;\n"
     "  if (soft_quit_t) {\n"
     "    if (st.state != ARMED) {\n"
     "      log_line(\"PS menu: %s closed itself %u ms after its quit button\", st.trk.id,\n"
     "               (unsigned)(g_now - soft_quit_t));\n"
     "      soft_quit_t = 0;\n"
     "    } else if (g_now - soft_quit_t < SOFT_QUIT_MS && g_now - soft_quit_t >= (SceUInt64)soft_quit_n * 1000) {\n"
     "      int r = rtlPressButtons(SCE_CTRL_L2, 30);\n"
     "      log_line(\"PS menu: %s quit button again (press %d) -> 0x%08X\", st.trk.id, soft_quit_n + 1, (unsigned)r);\n"
     "      soft_quit_n++;\n"
     "    } else if (g_now - soft_quit_t >= SOFT_QUIT_MS) {\n"
     "      soft_quit_t = 0;\n"
     "      int r = quit_kill();\n"
     "      log_line(\"PS menu: %s still running %u ms after its quit button, closed -> 0x%08X\", st.trk.id,\n"
     "               (unsigned)SOFT_QUIT_MS, (unsigned)r);\n"
     "    }\n"
     "  }\n"),
    ("main.c",
     "      int r = st.trk_appid ? sceAppMgrDestroyAppByAppId(st.trk_appid) : sceAppMgrDestroyAppByName(st.trk.id);\n"
     "      log_line(\"PS menu: quit %s (app id 0x%X) -> 0x%08X\", st.trk.id, (unsigned)st.trk_appid, (unsigned)r);\n",
     "      if (soft_quit_title(st.trk.id) && !soft_quit_t) {\n"
     "        int r = rtlPressButtons(SCE_CTRL_L2, 30);\n"
     "        log_line(\"PS menu: quit %s with its quit button (L2) -> 0x%08X\", st.trk.id, (unsigned)r);\n"
     "        if (r >= 0)\n"
     "          soft_quit_t = g_now ? g_now : 1, soft_quit_n = 1;\n"
     "      }\n"
     "      if (!soft_quit_t) {\n"
     "        int r = quit_kill();\n"
     "        log_line(\"PS menu: quit %s (app id 0x%X) -> 0x%08X\", st.trk.id, (unsigned)st.trk_appid, (unsigned)r);\n"
     "      }\n"),
]


PATCHES += [
    ("main.c",
     "  if (g_log_bytes >= LOG_MAX)\n"
     "    return;\n"
     "  static char buf[320];\n",
     "  static char buf[320];\n"),
    ("main.c",
     "  SceUID fd = sceIoOpen(LOG, SCE_O_WRONLY | SCE_O_CREAT | SCE_O_APPEND, 0666);\n"
     "  if (fd < 0)\n"
     "    return;\n",
     "  if (g_log_bytes >= LOG_MAX) { /* Vita Home build: full: the log goes on in a new file */\n"
     "    sceIoRemove(LOG_OLD);\n"
     "    sceIoRename(LOG, LOG_OLD);\n"
     "    g_log_bytes = 0;\n"
     "  }\n"
     "  SceUID fd = sceIoOpen(LOG, SCE_O_WRONLY | SCE_O_CREAT | SCE_O_APPEND, 0666);\n"
     "  if (fd < 0)\n"
     "    return;\n"),
]


PATCHES += [
    ("main.c",
     "        } else if (c == 0 && !st.cand_req && elapsed(st.t_cand) > HIDE_NO_PROCESS_MS) {\n"
     "          hide_stop(\"no process started: the launcher quit\");\n"
     "        }\n",
     "        } else if (c == 0 && !st.cand_req && elapsed(st.t_cand) > HIDE_NO_PROCESS_MS) {\n"
     "          hide_stop(\"no process started: the launcher quit\");\n"
     "        } else if (c == 0 && st.cand_req && elapsed(st.t_cand) > LAUNCH_FAIL_MS) {\n"
     "          /* Vita Home build: it asked for a launch, but nothing started: open it again */\n"
     "          Tid back = st.cand;\n"
     "          st.cand.id[0] = 0;\n"
     "          if (launch_fail_t && g_now - launch_fail_t < LAUNCH_FAIL_GAP_MS) {\n"
     "            log_line(\"%s: no process %u ms after its launch request; reopened it %u ms ago, not again\",\n"
     "                     back.id, (unsigned)LAUNCH_FAIL_MS, (unsigned)(g_now - launch_fail_t));\n"
     "            hide_stop(\"the launch failed\");\n"
     "          } else {\n"
     "            launch_fail_t = g_now ? g_now : 1;\n"
     "            log_line(\"%s: no process %u ms after its launch request: the launch failed\", back.id,\n"
     "                     (unsigned)LAUNCH_FAIL_MS);\n"
     "            open_title(back.id, 0x20000, \"\", \"launch failed\");\n"
     "          }\n"
     "          break;\n"
     "        }\n"),
    ("main.c",
     "#define LAUNCH_SURE_MAX_MS 60000\n",
     "#define LAUNCH_SURE_MAX_MS 60000\n"
     "/* Vita Home build: a launch request with no new process this long after: failed (reopen) */\n"
     "#define LAUNCH_FAIL_MS 6000\n"
     "#define LAUNCH_FAIL_GAP_MS 60000\n"
     "static SceUInt64 launch_fail_t; /* when a failed launch last reopened its launcher */\n"),
]


def run(args, cwd):
    env = dict(os.environ)
    env["VITASDK"] = str(SDK)
    env["PATH"] = str(BIN) + os.pathsep + env.get("PATH", "")
    exe = BIN / (args[0] + ".exe")
    r = subprocess.run([str(exe if exe.exists() else args[0])] + [str(a) for a in args[1:]], cwd=cwd, env=env,
                       capture_output=True, text=True)
    if r.returncode != 0:
        sys.exit(f"{args[0]} failed ({r.returncode}):\n{r.stdout}{r.stderr}")
    out = (r.stdout + r.stderr).strip()
    if out:
        print(out)


def patch(src, upstream):
    if upstream:
        return 0
    for name, old, new in PATCHES:
        p = src / "plugin" / name
        text = p.read_text(encoding="utf-8")
        if text.count(old) != 1:
            sys.exit(f"patch does not apply to plugin/{name} ({text.count(old)} matches):\n{old}")
        p.write_text(text.replace(old, new), encoding="utf-8", newline="\n")
    for name, old, new in KPATCHES:
        p = src / "hide-livearea" / name
        text = p.read_text(encoding="utf-8")
        if text.count(old) != 1:
            sys.exit(f"patch does not apply to hide-livearea/{name} ({text.count(old)} matches):\n{old}")
        p.write_text(text.replace(old, new), encoding="utf-8", newline="\n")
    return len(PATCHES) + len(KPATCHES)


def stubs(hide):
    """The kernel plugin's ELF, its export list and the weak stub library the user plugin links."""
    b = hide / "build"
    b.mkdir(parents=True, exist_ok=True)
    run(["arm-vita-eabi-gcc", *KERNEL_CFLAGS, "main.c", *("-l" + l for l in KERNEL_LIBS),
         "-o", "build/return-to-launcher-hide-livearea.elf"], hide)
    run(["vita-elf-create", "-e", "exports.yml", "build/return-to-launcher-hide-livearea.elf",
         "build/return-to-launcher-hide-livearea.velf"], hide)
    run(["vita-make-fself", "-c", "build/return-to-launcher-hide-livearea.velf",
         "build/return-to-launcher-hide-livearea.skprx"], hide)
    run(["vita-elf-export", "k", "build/return-to-launcher-hide-livearea.elf", "exports.yml",
         "build/exports_out.yml"], hide)
    run(["vita-libs-gen", "build/exports_out.yml", "build/stubs"], hide)
    sd = b / "stubs"
    objs = []
    for s in sorted(sd.glob("*.S")):
        o = s.with_suffix(".wo")
        run(["arm-vita-eabi-as", "--defsym", "GEN_WEAK_EXPORTS=1", s.name, "-o", o.name], sd)
        objs.append(o.name)
    run(["arm-vita-eabi-ar", "cru", "libRtlHideLiveArea_stub_weak.a", *objs], sd)
    run(["arm-vita-eabi-ranlib", "libRtlHideLiveArea_stub_weak.a"], sd)
    return sd


def main(argv):
    upstream = "--upstream" in argv
    src = OUT / "src"
    if OUT.exists():
        shutil.rmtree(OUT)
    shutil.copytree(SRC, src)
    n = patch(src, upstream)
    version = (src / "VERSION").read_text(encoding="utf-8").strip()
    sd = stubs(src / "hide-livearea")
    pl = src / "plugin"
    (pl / "build").mkdir(exist_ok=True)
    run(["arm-vita-eabi-gcc", *USER_CFLAGS, f'-DRTL_VERSION="{version}"', "main.c", "-L" + str(sd),
         *("-l" + l for l in USER_LIBS), "-o", "build/return-to-launcher.elf"], pl)
    run(["vita-elf-create", "-e", "exports.yml", "build/return-to-launcher.elf", "build/return-to-launcher.velf"], pl)
    run(["vita-make-fself", "-c", "build/return-to-launcher.velf", "build/return-to-launcher.suprx"], pl)
    DIST.mkdir(parents=True, exist_ok=True)
    name = "return-to-launcher-upstream.suprx" if upstream else "return-to-launcher.suprx"
    out = DIST / name
    shutil.copyfile(pl / "build" / "return-to-launcher.suprx", out)
    data = out.read_bytes()
    print(f"{out.relative_to(ROOT)}  {len(data)} bytes  sha256 {hashlib.sha256(data).hexdigest()[:16]}"
          f"  (version {version}, {n} patches)")
    if not upstream:
        kout = DIST / "return-to-launcher-hide-livearea.skprx"
        shutil.copyfile(src / "hide-livearea" / "build" / "return-to-launcher-hide-livearea.skprx", kout)
        kd = kout.read_bytes()
        print(f"{kout.relative_to(ROOT)}  {len(kd)} bytes  sha256 {hashlib.sha256(kd).hexdigest()[:16]}")


if __name__ == "__main__":
    main(sys.argv[1:])
