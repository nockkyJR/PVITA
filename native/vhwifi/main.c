/* vhwifi.suprx: Vita Home's Wi-Fi switch and reconnect.
 *
 * Lua Player Plus can read the Wi-Fi state but not switch it, so Vita Home loads this module with
 * System.loadUserPlugin. It does one job in module_start and Vita Home unloads it again
 * (System.unloadUserPlugin):
 *   reads  ux0:data/VitaHome/wifi_req.txt
 *          "on", "off": switch the radio
 *          "icm":       reconnect now (only when the radio is on and netctl is not connected)
 *          anything else / missing ("query", "status"): report only
 *   writes ux0:data/VitaHome/wifi_state.txt, one line:
 *          "config=0x... on=0|1 blocked=0|1 set=0x... reg=0x... after=0x...
 *           net=N ip=a.b.c.d|- icm=0x... via=X\n"
 *          set, reg and icm are 0x00000001 when not tried.
 *          net: netctl Inet state (0 disconnected, 1 connecting, 2 getting an IP, 3 connected);
 *               -1 when it could not be read (SceLibNetCtl not loaded or not initialised).
 *          ip:  the IP address, "-" when there is none.
 *          via: how "icm" was sent: "turbo" (Wi-Fi Turbo's mailbox took it), "net" (our own
 *               IcmConnect), "busy" (Wi-Fi Turbo is there but its mailbox refused it; not
 *               sent again), "none" (neither worked), "up" (already connected: not sent),
 *               "off" (radio off: not sent), "-" (not asked).
 *
 * Wi-Fi Turbo (installed 0.7.2 and later) exports the kernel library SceWifiTurbo (NID 0xDDC3C340,
 * syscall) with wqUiSubmit (NID 0x2A3ADF8E): a 64-byte command line that SceShell's 1 Hz pump runs;
 * "icm" there calls IcmConnect from SceShell. The import is weak (wifiturbo_stub.S): without
 * Wi-Fi Turbo the module still loads and the stub returns -1, and we fall back to calling
 * SceNet's IcmConnect ourselves. Every SceNet / SceNetCtl function is resolved at run time with
 * taiGetModuleExportFunc, so a missing module is an error code, never a failed load.
 *
 * Facts this relies on (from public homebrew; no code taken): sceWlanGetConfiguration() returns
 * flags; Wi-Fi is on when (flags & 9) != 0; it cannot be switched while 0x200 is set;
 * sceWlanSetConfiguration(on) switches it (0: done); the Settings app's switch is the registry
 * key /CONFIG/NET wifi_flag, kept in step after a switch. IcmConnect(socket, 0x80) starts the
 * shell's "connect to a saved network now" (SceNet 0x9E8A69FD/0x93F2FF08 or 0x6BF8B2A2/0x84257F65,
 * as Wi-Fi Turbo's netjoin.c documents). */
#include <psp2/io/fcntl.h>
#include <psp2/kernel/clib.h>
#include <psp2/kernel/modulemgr.h>
#include <psp2/net/netctl.h>
#include <psp2/registrymgr.h>
#include <taihen.h>

unsigned int sceWlanGetConfiguration(void);
int sceWlanSetConfiguration(int on);
int wqUiSubmit(const char *line); /* weak: wifiturbo_stub.S */

#define REQ_FILE "ux0:data/VitaHome/wifi_req.txt"
#define OUT_FILE "ux0:data/VitaHome/wifi_state.txt"
#define WLAN_ON 9
#define WLAN_BLOCKED 0x200

#define REQ_REPORT -1
#define REQ_OFF 0
#define REQ_ON 1
#define REQ_ICM 2

#define NOT_TRIED 1

#define NET_MOD "SceNet"
#define NET_LIB 0x6BF8B2A2u
#define NET_NID_SOCKET 0xF084FCE3u
#define NET_NID_CLOSE 0x29822B4Du
#define ICM_LIB_INTERNAL 0x9E8A69FDu
#define ICM_NID_INTERNAL 0x93F2FF08u
#define ICM_NID_PUBLIC 0x84257F65u
#define ICM_DONTWAIT 0x80
#define NETCTL_MOD "SceLibNetCtl"
#define NETCTL_LIB 0xC6083AE1u
#define NETCTL_NID_STATE 0x6D26AC68u
#define NETCTL_NID_INFO 0xB26D07F3u
#define NETCTL_CONNECTED 3

#define ERR_UNRESOLVED 0x80010002u /* our own "could not be found" */

static int request(void) {
  char b[8];
  sceClibMemset(b, 0, sizeof(b));
  SceUID fd = sceIoOpen(REQ_FILE, SCE_O_RDONLY, 0);
  if (fd < 0)
    return REQ_REPORT;
  sceIoRead(fd, b, sizeof(b) - 1);
  sceIoClose(fd);
  if (sceClibStrncmp(b, "on", 2) == 0)
    return REQ_ON;
  if (sceClibStrncmp(b, "off", 3) == 0)
    return REQ_OFF;
  if (sceClibStrncmp(b, "icm", 3) == 0)
    return REQ_ICM;
  return REQ_REPORT;
}

static void *resolve(const char *mod, unsigned int lib, unsigned int nid) {
  uintptr_t fp = 0;
  if (taiGetModuleExportFunc(mod, lib, nid, &fp) < 0)
    return 0;
  return (void *)fp;
}

/* netctl state, or -1; ip gets the address or "-" */
static int link_state(char *ip, int iplen) {
  int (*get_state)(int *) = resolve(NETCTL_MOD, NETCTL_LIB, NETCTL_NID_STATE);
  int (*get_info)(int, void *) = resolve(NETCTL_MOD, NETCTL_LIB, NETCTL_NID_INFO);
  int state = -1;
  sceClibStrncpy(ip, "-", iplen);
  if (get_state) {
    int s = -1;
    if (get_state(&s) >= 0 && s >= 0 && s <= NETCTL_CONNECTED)
      state = s;
  }
  if (get_info && state == NETCTL_CONNECTED) {
    SceNetCtlInfo info;
    sceClibMemset(&info, 0, sizeof(info));
    if (get_info(SCE_NETCTL_INFO_GET_IP_ADDRESS, &info) >= 0 && info.ip_address[0]) {
      info.ip_address[sizeof(info.ip_address) - 1] = 0;
      sceClibStrncpy(ip, info.ip_address, iplen);
      ip[iplen - 1] = 0;
    }
  }
  return state;
}

/* Our own IcmConnect from this process (Lua Player Plus has SceNet initialised once
 * Network.init has run). */
static int own_icm(void) {
  int (*icm)(int, int) = resolve(NET_MOD, ICM_LIB_INTERNAL, ICM_NID_INTERNAL);
  if (!icm)
    icm = resolve(NET_MOD, NET_LIB, ICM_NID_PUBLIC);
  int (*sock_open)(const char *, int, int, int) = resolve(NET_MOD, NET_LIB, NET_NID_SOCKET);
  int (*sock_close)(int) = resolve(NET_MOD, NET_LIB, NET_NID_CLOSE);
  if (!icm || !sock_open || !sock_close)
    return (int)ERR_UNRESOLVED;
  int s = sock_open("VhwifiIcm", 2 /* AF_INET */, 2 /* SOCK_DGRAM */, 0);
  if (s < 0)
    return s;
  int r = icm(s, ICM_DONTWAIT);
  sock_close(s);
  return r;
}

void _start() __attribute__((weak, alias("module_start")));
int module_start(SceSize args, void *argp) {
  (void)args;
  (void)argp;
  int want = request();
  unsigned int config = sceWlanGetConfiguration();
  int on = (config & WLAN_ON) != 0, blocked = (config & WLAN_BLOCKED) != 0;
  int set = NOT_TRIED, reg = NOT_TRIED, icm = NOT_TRIED;
  const char *via = "-";
  if ((want == REQ_ON || want == REQ_OFF) && want != on && !blocked) {
    set = sceWlanSetConfiguration(want);
    if (set == 0)
      reg = sceRegMgrSetKeyInt("/CONFIG/NET", "wifi_flag", want);
  }
  char ip[24];
  int net = link_state(ip, sizeof(ip));
  if (want == REQ_ICM) {
    if (!on) {
      via = "off";
    } else if (net == NETCTL_CONNECTED) {
      via = "up";
    } else {
      static char line[64]; /* wqUiSubmit copies all 64 bytes */
      sceClibMemset(line, 0, sizeof(line));
      sceClibStrncpy(line, "icm", sizeof(line));
      icm = wqUiSubmit(line);
      if (icm == 0) {
        via = "turbo";
      } else if (((unsigned int)icm >> 16) == 0xBFFFu) {
        /* a WQ_ERR_* from the syscall layer: Wi-Fi Turbo is there but its mailbox is full or
         * busy. Its own watcher is running, so do not start a second connect beside it. */
        via = "busy";
      } else {
        icm = own_icm();
        via = icm >= 0 ? "net" : "none";
      }
    }
  }
  unsigned int after = sceWlanGetConfiguration();
  char out[224];
  int n = sceClibSnprintf(out, sizeof(out),
                          "config=0x%08X on=%d blocked=%d set=0x%08X reg=0x%08X after=0x%08X"
                          " net=%d ip=%s icm=0x%08X via=%s\n",
                          config, on, blocked, (unsigned int)set, (unsigned int)reg, after, net, ip,
                          (unsigned int)icm, via);
  SceUID fd = sceIoOpen(OUT_FILE, SCE_O_WRONLY | SCE_O_CREAT | SCE_O_TRUNC, 0666);
  if (fd >= 0) {
    if (n > 0)
      sceIoWrite(fd, out, n < (int)sizeof(out) ? n : (int)sizeof(out) - 1);
    sceIoClose(fd);
  }
  return SCE_KERNEL_START_SUCCESS;
}

int module_stop(SceSize args, void *argp) {
  (void)args;
  (void)argp;
  return SCE_KERNEL_STOP_SUCCESS;
}
