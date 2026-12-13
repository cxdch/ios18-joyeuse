/*
 * Render the console and the branded boot screen on the host:
 *   ./out/host_test   ->  out/host.ppm (text console), out/preview/ (boot screen stages)
 */
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include "bootui.h"
#include "charge_mode.h"
#include "console.h"
#include "fbui.h"
#include "charge.h"
#include "artdraw.h"
#include "pmic.h"

static int checks, failures;
#define CHECK(c) do { checks++; if (!(c)) { failures++; printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); } } while (0)

extern uint32_t host_imem_rr;
const char *charge_mode_how(void);
void charge_mode_reset(void);
void host_pmic_reset(void);

static uint8_t dtb_buf[1024];

static void put_be32(uint8_t *p, uint32_t v)
{
	p[0] = (uint8_t)(v >> 24);
	p[1] = (uint8_t)(v >> 16);
	p[2] = (uint8_t)(v >> 8);
	p[3] = (uint8_t)v;
}

static uintptr_t make_dtb(const char *bootargs)
{
	memset(dtb_buf, 0, sizeof dtb_buf);
	uint32_t off = 40;
	put_be32(dtb_buf + off, 1); off += 4;		/* FDT_BEGIN_NODE "" */
	off += 4;
	put_be32(dtb_buf + off, 1); off += 4;		/* FDT_BEGIN_NODE "chosen" */
	memcpy(dtb_buf + off, "chosen", 7); off += 8;
	if (bootargs) {
		uint32_t len = (uint32_t)strlen(bootargs) + 1;
		put_be32(dtb_buf + off, 3); off += 4;	/* FDT_PROP */
		put_be32(dtb_buf + off, len); off += 4;
		put_be32(dtb_buf + off, 0); off += 4;	/* nameoff 0 -> "bootargs" */
		memcpy(dtb_buf + off, bootargs, len);
		off += (len + 3) & ~3u;
	}
	put_be32(dtb_buf + off, 2); off += 4;		/* FDT_END_NODE */
	put_be32(dtb_buf + off, 2); off += 4;		/* FDT_END_NODE */
	put_be32(dtb_buf + off, 9); off += 4;		/* FDT_END */
	uint32_t str_off = off;
	memcpy(dtb_buf + str_off, "bootargs", 9);
	uint32_t total = str_off + 12;
	put_be32(dtb_buf + 0, 0xd00dfeedU);
	put_be32(dtb_buf + 4, total);
	put_be32(dtb_buf + 8, 40);
	put_be32(dtb_buf + 12, str_off);
	put_be32(dtb_buf + 16, 40);
	put_be32(dtb_buf + 20, 17);
	put_be32(dtb_buf + 24, 16);
	return (uintptr_t)dtb_buf;
}

#define MOCK_APIDS 16
static uint16_t mock_ppid[MOCK_APIDS];
static uint8_t mock_owner[MOCK_APIDS];
static uint8_t mock_obs_drop[MOCK_APIDS], mock_ch_drop[MOCK_APIDS];
static uint32_t mock_obs_st[MOCK_APIDS], mock_obs_rdata[MOCK_APIDS], mock_obs_cmds[MOCK_APIDS];
static uint32_t mock_ch_st[MOCK_APIDS], mock_ch_wdata[MOCK_APIDS], mock_ch_cmds[MOCK_APIDS];
static uint8_t mock_regs[8][0x10000];
static uint32_t mock_spmi_ver = 0x50000000u, mock_spmi_count = MOCK_APIDS;

uint32_t host_spmi_rd(uintptr_t a)
{
	if (a == 0x0c440000UL)
		return mock_spmi_ver;
	if (a == 0x0c440004UL)
		return mock_spmi_count;
	if (a >= 0x0c440900UL && a < 0x0c440900UL + 4 * MOCK_APIDS) {
		unsigned i = (unsigned)((a - 0x0c440900UL) / 4);
		return mock_ppid[i] ? ((uint32_t)mock_ppid[i] << 8) | 1u : 0;
	}
	if (a >= 0x0c40a700UL && a < 0x0c40a700UL + 4 * MOCK_APIDS) {
		unsigned i = (unsigned)((a - 0x0c40a700UL) / 4);
		return mock_owner[i];
	}
	if (a >= 0x0e600000UL && a < 0x0e600000UL + 0x80 * MOCK_APIDS) {
		unsigned apid = (unsigned)((a - 0x0e600000UL) / 0x80);
		unsigned reg = (unsigned)((a - 0x0e600000UL) % 0x80);
		if (reg == 0x08)
			return mock_obs_st[apid];
		if (reg == 0x18)
			return mock_obs_rdata[apid];
	}
	if (a >= 0x0c600000UL && a < 0x0c600000UL + 0x10000UL * MOCK_APIDS) {
		unsigned apid = (unsigned)((a - 0x0c600000UL) / 0x10000UL);
		unsigned reg = (unsigned)((a - 0x0c600000UL) % 0x10000UL);
		if (reg == 0x08)
			return mock_ch_st[apid];
	}
	return 0;
}

void host_spmi_wr(uintptr_t a, uint32_t v)
{
	if (a >= 0x0e600000UL && a < 0x0e600000UL + 0x80 * MOCK_APIDS) {
		unsigned apid = (unsigned)((a - 0x0e600000UL) / 0x80);
		unsigned reg = (unsigned)((a - 0x0e600000UL) % 0x80);
		if (reg == 0) {
			mock_obs_cmds[apid]++;
			uint16_t ppid = mock_ppid[apid];
			unsigned sid = (ppid >> 8) & 0x7u, p = ppid & 0xffu, r = (v >> 4) & 0xffu;
			if (mock_obs_drop[apid] > 0) {
				mock_obs_drop[apid]--;
				mock_obs_st[apid] = 0x09u;	/* DONE | DROPPED */
			} else {
				mock_obs_st[apid] = 0x01u;	/* DONE */
				mock_obs_rdata[apid] = mock_regs[sid][(p << 8) | r];
			}
		}
		return;
	}
	if (a >= 0x0c600000UL && a < 0x0c600000UL + 0x10000UL * MOCK_APIDS) {
		unsigned apid = (unsigned)((a - 0x0c600000UL) / 0x10000UL);
		unsigned reg = (unsigned)((a - 0x0c600000UL) % 0x10000UL);
		if (reg == 0x10) {
			mock_ch_wdata[apid] = v;
		} else if (reg == 0x00) {
			mock_ch_cmds[apid]++;
			uint16_t ppid = mock_ppid[apid];
			unsigned sid = (ppid >> 8) & 0x7u, p = ppid & 0xffu;
			unsigned r = (v >> 4) & 0xffu, len = (v & 7u) + 1u;
			if (mock_ch_drop[apid] > 0) {
				mock_ch_drop[apid]--;
				mock_ch_st[apid] = 0x09u;
			} else {
				mock_regs[sid][(p << 8) | r] = (uint8_t)mock_ch_wdata[apid];
				if (len > 1)
					mock_regs[sid][(p << 8) | ((r + 1u) & 0xffu)] = (uint8_t)(mock_ch_wdata[apid] >> 8);
				mock_ch_st[apid] = 0x01u;
			}
		}
	}
}

static void mock_spmi_setup(void)
{
	host_pmic_reset();
	memset(mock_ppid, 0, sizeof mock_ppid);
	memset(mock_owner, 0, sizeof mock_owner);
	memset(mock_obs_drop, 0, sizeof mock_obs_drop);
	memset(mock_ch_drop, 0, sizeof mock_ch_drop);
	memset(mock_obs_st, 0, sizeof mock_obs_st);
	memset(mock_obs_rdata, 0, sizeof mock_obs_rdata);
	memset(mock_obs_cmds, 0, sizeof mock_obs_cmds);
	memset(mock_ch_st, 0, sizeof mock_ch_st);
	memset(mock_ch_wdata, 0, sizeof mock_ch_wdata);
	memset(mock_ch_cmds, 0, sizeof mock_ch_cmds);
	memset(mock_regs, 0, sizeof mock_regs);
	mock_spmi_ver = 0x50000000u;
	mock_spmi_count = MOCK_APIDS;
#if defined(BOARD_JOYEUSE)
	mock_ppid[0] = 0x008;
	mock_ppid[1] = 0x010;
	mock_ppid[2] = 0x011;
	mock_ppid[3] = 0x012;
	mock_ppid[4] = 0x013;
	mock_ppid[5] = 0x016;
	mock_ppid[6] = 0x048;
	mock_ppid[7] = 0x0b6;
	mock_ppid[8] = 0x5d8;
	mock_ppid[9] = 0x5d9;
	mock_ppid[10] = 0x040;	/* disallowed on joyeuse */
	mock_ppid[11] = 0x060;	/* disallowed on joyeuse */
#else
	mock_ppid[0] = 0x008;
	mock_ppid[1] = 0x210;
	mock_ppid[2] = 0x213;
	mock_ppid[3] = 0x216;
	mock_ppid[4] = 0x240;
	mock_ppid[5] = 0x241;
	mock_ppid[6] = 0x3d8;
	mock_ppid[7] = 0x3d9;
#endif
}

static void test_pmic(void)
{
	mock_spmi_setup();
	CHECK(pmic_init() == 0);

#if defined(BOARD_JOYEUSE)
	/* SID 0 PON keys & reason must be reachable even with SID_PM8998 == SID_PMI8998 == 0 */
	mock_regs[0][0x0808] = 0x90;
	mock_regs[0][0x0810] = PMIC_KEY_POWER | PMIC_KEY_VOLDN;
	CHECK(pmic_pon_reason() == 0x90);
	CHECK(pmic_keys() == (PMIC_KEY_POWER | PMIC_KEY_VOLDN));

	/* SP_STATUS_DROPPED retry: 2 drops then success; 4 drops fails */
	mock_obs_drop[0] = 2;
	CHECK(pmic_pon_reason() == 0x90);
	CHECK(mock_obs_drop[0] == 0);
	mock_obs_drop[0] = 4;
	CHECK(pmic_pon_reason() == -1);
	CHECK(mock_obs_drop[0] == 0);
	/* APID is NOT poisoned after DROPPED failure */
	CHECK(pmic_pon_reason() == 0x90);

	/* Joyeuse allowlist on SID 0: 0x10, 0x11, 0x12, 0x13, 0x16 allowed; 0x40, 0x60 refused */
	uint8_t val = 0;
	mock_regs[0][0x1006] = 0x02;
	mock_regs[0][0x110b] = 0x11;
	mock_regs[0][0x1210] = 0x22;
	mock_regs[0][0x1310] = 0x10;
	mock_regs[0][0x1607] = 0x50;
	CHECK(pmic_chg_read(0x1006, &val) == 0 && val == 0x02);
	CHECK(pmic_chg_read(0x110b, &val) == 0 && val == 0x11);
	CHECK(pmic_chg_read(0x1210, &val) == 0 && val == 0x22);
	CHECK(pmic_chg_read(0x1310, &val) == 0 && val == 0x10);
	CHECK(pmic_chg_read(0x1607, &val) == 0 && val == 0x50);
	uint32_t c10 = mock_obs_cmds[10], c11 = mock_obs_cmds[11];
	CHECK(pmic_chg_read(0x4009, &val) == -1 && mock_obs_cmds[10] == c10);
	CHECK(pmic_chg_read(0x6040, &val) == -1 && mock_obs_cmds[11] == c11);

	/* PM6150 PON pull-ups (0x0870) and write allowlist */
	mock_regs[0][0x0870] = 0x00;
	mock_ch_drop[0] = 1;	/* write retries DROPPED too */
	pmic_pon_pullups();
	CHECK(mock_regs[0][0x0870] == 0x03 && mock_ch_drop[0] == 0 && mock_ch_cmds[0] == 2);
	pmic_pon_pullups();
	CHECK(mock_ch_cmds[0] == 2);	/* no redundant write when already 0x03 */
	CHECK(pmic_chg_write(0x0870, 0x00) == -1 && mock_regs[0][0x0870] == 0x03);
	CHECK(pmic_chg_write(0x1643, 0x01) == 0 && mock_regs[0][0x1643] == 0x01);

	/* PON_SOFT_RB_SPARE (0x088f[7:1]): bootloader=2 (0x04), normal=0, bit 0 preserved */
	mock_regs[0][0x088f] = 0x01;
	mock_ch_drop[0] = 1;
	CHECK(pmic_pon_reboot_mode(2u) == 0 && mock_regs[0][0x088f] == 0x05 && mock_ch_drop[0] == 0);
	uint32_t ch0_before = mock_ch_cmds[0];
	CHECK(pmic_pon_reboot_mode(2u) == 0 && mock_ch_cmds[0] == ch0_before);	/* already set: no rewrite */
	CHECK(pmic_pon_reboot_mode(0u) == 0 && mock_regs[0][0x088f] == 0x01);
	CHECK(pmic_chg_write(0x088f, 0x04) == -1 && mock_regs[0][0x088f] == 0x01);
	/* Self-initializes SPMI if pmic_init() wasn't called yet (CHARGER=0) */
	host_pmic_reset();
	CHECK(pmic_pon_reboot_mode(2u) == 0 && mock_regs[0][0x088f] == 0x05);

	/* QGauge battery reading + SDAM + 0x8000 rejection */
	struct pmic_batt b;
	mock_regs[0][0x1308] = 0x08;	/* DCP */
	mock_regs[0][0x1006] = 0x02;	/* FAST */
	mock_regs[0][0x4808] = 0x01;	/* QG_STATUS1 present */
	mock_regs[0][0x4805] = 0x04;	/* QG subtype 4 (305.176 uA/LSB) */
	uint16_t raw_v = 20552;		/* 4000 mV */
	mock_regs[0][0x48c0] = (uint8_t)raw_v;
	mock_regs[0][0x48c1] = (uint8_t)(raw_v >> 8);
	uint16_t raw_i = (uint16_t)(-3000);	/* negative = charging -> +915 mA */
	mock_regs[0][0x48c2] = (uint8_t)raw_i;
	mock_regs[0][0x48c3] = (uint8_t)(raw_i >> 8);
	mock_regs[0][0xb646] = 0x01;	/* SDAM valid */
	mock_regs[0][0xb647] = 67;	/* 67% */
	pmic_read_batt(&b);
	CHECK(b.valid == 1 && b.usb_present == 1 && b.chg == PMIC_CHG_CHARGING);
	CHECK(b.mv == 4000 && b.soc == 67 && b.msoc_raw == 67 && b.ma_valid == 1 && b.ma == 915);

	/* 0x8000 invalid QG current must set ma_valid = 0 while keeping voltage/SOC valid */
	mock_regs[0][0x48c2] = 0x00;
	mock_regs[0][0x48c3] = 0x80;
	pmic_read_batt(&b);
	CHECK(b.valid == 1 && b.ma_valid == 0 && b.soc == 67);

	/* Unknown QG_SUBTYPE must set ma_valid = 0 */
	mock_regs[0][0x4805] = 0x01;
	mock_regs[0][0x48c2] = 0x10;
	mock_regs[0][0x48c3] = 0x00;
	pmic_read_batt(&b);
	CHECK(b.valid == 1 && b.ma_valid == 0);

	/* 0x8000 invalid QG voltage must set valid = 0 */
	mock_regs[0][0x48c0] = 0x00;
	mock_regs[0][0x48c1] = 0x80;
	pmic_read_batt(&b);
	CHECK(b.valid == 0);

	/* WLED5 on SID 5 */
	mock_regs[5][0xd846] = 0x80;
	mock_regs[5][0xd953] = 0xaa;
	mock_regs[5][0xd954] = 0x06;
	mock_regs[5][0xd963] = 0xbb;
	mock_regs[5][0xd964] = 0x06;
	uint16_t w[2] = { 0, 0 };
	CHECK(pmic_wled_enabled() == 1);
	CHECK(pmic_wled_get(w) == 0 && w[0] == 0x06aa && w[1] == 0x06bb);
#else
	mock_regs[0][0x0808] = 0x10;
	mock_regs[0][0x0810] = PMIC_KEY_POWER;
	CHECK(pmic_pon_reason() == 0x10);
	CHECK(pmic_keys() == PMIC_KEY_POWER);
	mock_regs[2][0x1310] = 0x10;
	mock_regs[2][0x1006] = 0x02;
	mock_regs[2][0x4009] = 128;
	uint16_t fg_v = 32769;	/* 4000 mV */
	mock_regs[2][0x41a0] = (uint8_t)fg_v;
	mock_regs[2][0x41a1] = (uint8_t)(fg_v >> 8);
	struct pmic_batt b;
	pmic_read_batt(&b);
	CHECK(b.valid == 1 && b.mv == 4000 && b.msoc_raw == 128);
	mock_regs[3][0xd846] = 0x80;
	CHECK(pmic_wled_enabled() == 1);
	mock_regs[0][0x088f] = 0x01;
	CHECK(pmic_pon_reboot_mode(2u) == 0 && mock_regs[0][0x088f] == 0x01);
	CHECK(pmic_chg_write(0x088f, 0x04) == -1 && mock_regs[0][0x088f] == 0x01);
#endif
}

static uint32_t host_fb[FB_H * FB_STRIDE / 4];

static void dump(const char *path)
{
	FILE *f = fopen(path, "wb");
	if (!f)
		return;
	fprintf(f, "P6 %d %d 255\n", FB_W, FB_H);
	for (int i = 0; i < FB_W * FB_H; i++) {
		unsigned char px[3] = { host_fb[i] >> 16, host_fb[i] >> 8, host_fb[i] };
		fwrite(px, 1, 3, f);
	}
	fclose(f);
}

int main(void)
{
	con_fb = host_fb;
	con_clear(BG_BOOT);
	con_str("ENXERTO", "sweet milestone 2");
	con_hex("MMFR0", 0x0000000000101122ULL);
	con_hex2("PSCI", "ver=", 0x10001, "smccc=", 0x10002);
	con_hex2("CPU7", "ret=", 0, "mpidr=", 0x81000700);
	dump("out/host.ppm");

	/* Boot screen as loader.c drives it (same strings, stages and log lines). */
	bootui_init();
	bootui_progress(40, "INITRD FOUND");
	con_hex2("INITRD", "lo=", 0x85400000, "hi=", 0x86100000);
	dump("out/preview/boot-0-initrd.ppm");
	con_hex2("PHYS", "base=", 0x80000000, "size=", 0x80000000);
	con_hex("VIRT", 0xfffffff007004000ULL);
	con_hex("ENTRY", 0xfffffff007b14c28ULL);
	bootui_progress(70, "PAYLOAD OK");
	con_hex2("MMU", "rc=", 0, "l3=", 3);
	bootui_progress(100, "MMU ON");
	con_hex2("INFLATE", "in=", 0x2400000, "out=", 0x5a00000);
	bootui_mib("INFLATE", 0, 311, 100, 900);
	bootui_mib("INFLATE", 140, 311, 100, 900);
	dump("out/preview/boot-1-inflate-45pct.ppm");
	bootui_mib("INFLATE", 311, 311, 100, 900);
	bootui_progress(920, "SEGMENTS READY");
	con_hex2("SEGS", "n=", 4, "end=", 0x8a000000);
	bootui_progress(960, "BOOT ARGS");
	con_hex2("BOOTARG", "pa=", 0x8a400000, "top=", 0x8a404000);
	bootui_progress(1000, "STARTING IOS");
	con_hex("JUMP", 0x80f14c28ULL);
	con_str("XNU", "jumping (fbcon clears screen)");
	dump("out/preview/boot-2-jump.ppm");
	bootui_handoff();
	dump("out/preview/boot-2b-handoff.ppm");

	/* Failure on the boot screen, then the text fallback / panic screens. */
	bootui_init();
	bootui_progress(100, "MMU ON");
	con_hex2("INFLATE", "rc=", (uint32_t)-3, "got=", 0x1234);
	bootui_fail("inflate failed");
	dump("out/preview/boot-3-fail.ppm");

	con_clear(BG_PANIC);
	con_str("PANIC", "sync exception");
	con_hex("ESR", 0x96000010);
	dump("out/preview/panic.ppm");

	/* Bergamota fastboot screen states (bergamota.c derives the same strings from USB/protocol state). */
	fbui_init("no payload");
	fbui_status("CONNECT TO YOUR MAC", "plug in the USB cable", FBUI_NOBAR, FBUI_OK_COLOR);
	dump("out/preview/fastboot-0-connect.ppm");
	fbui_diag("usb no host  ev 00000012 rst 00000001 setup 00000000 last 00000000",
		  "dwc3 id 5533330a dsts 00000000 gctl 00000000/00004000 qusb 00000000 pll 00000000 smmu 00000000/00000000",
		  "buf b8000000+1024MiB  cmd getvar:max-download-size  reply OKAY");
	dump("out/preview/fastboot-1-connect-diag.ppm");
	fbui_diag(0, 0, 0);
	fbui_status("CONNECTED", "waiting for fastboot commands", FBUI_NOBAR, TEXT);
	dump("out/preview/fastboot-2-connected.ppm");
	fbui_status("RECEIVING 0%", "(0.0 / 17.0 MiB)", 0, TEXT);
	fbui_status("RECEIVING 34%", "(5.8 / 17.0 MiB)", 340, TEXT);
	dump("out/preview/fastboot-3-receiving.ppm");
	fbui_status("READY", "image in memory: 17.0 MiB", 1000, TEXT);
	dump("out/preview/fastboot-4-ready.ppm");
	fbui_status("BOOTING PAYLOAD", "stopping USB, handing over", 1000, TEXT);
	dump("out/preview/fastboot-5-booting.ppm");
	fbui_init("restart reason");
	fbui_status("REBOOTING", "to the bootloader", FBUI_NOBAR, FBUI_OK_COLOR);
	dump("out/preview/fastboot-6-rebooting.ppm");

	/* error: the loader's recorded log replayed small under the red status */
	fbui_init("cmdline");
	fbui_error("inflate failed", "back to ABL fastboot in 20 s");
	fbui_diag("usb configured  ev 00000412 rst 00000002 setup 00000031 last 00000680",
		  "dwc3 id 5533330a dsts 00000800 gctl 00000000/00004000 qusb 00000000 pll 00000000 smmu 00000000/00000000",
		  "buf b8000000+1024MiB  cmd boot  reply FAIL inflate failed");
	dump("out/preview/fastboot-7-error.ppm");

	/* Off-mode charging screen with fake PMIC readings (same mapping as charge_mode.c). */
	static const struct {
		const char *name;
		struct pmic_batt b;
	} cs[] = {
		{ "15-charging", { 1, 15, 3612, 1480, 1, 1, PMIC_CHG_CHARGING, 3, 0x04, 0x25 } },
		{ "62-charging", { 1, 62, 4120, 1100, 1, 1, PMIC_CHG_CHARGING, 3, 0x04, 0x9e } },
		{ "100-charged", { 1, 100, 4352, 0, 1, 1, PMIC_CHG_FULL, 5, 0x04, 0xff } },
		{ "8-not-charging", { 1, 8, 3480, -310, 1, 0, PMIC_CHG_NONE, 0, 0, 0x14 } },
		{ "unavailable", { 0, 0, 0, 0, 0, 1, PMIC_CHG_NONE, 0, 0x04, 0 } },
	};
	for (unsigned i = 0; i < sizeof cs / sizeof cs[0]; i++) {
		struct charge_view v;
		char path[96];
		snprintf(path, sizeof path, "out/preview/charge-%s.ppm", cs[i].name);
		charge_ui_init();
		charge_view_from(&v, &cs[i].b);
		charge_ui_update(&v);
		charge_ui_diag("pmic ok  msoc b8  chg 3  usbin 1  apsd 04  pon 10",
			       "wled 07ff/07ff  entered via mode=charger");
		dump(path);
	}
	/* incremental update (62 -> 63 %) and the "fastboot could not start" notice */
	{
		struct charge_view v = { CHARGE_CHARGING, 62, 4120, 1100, 1 };
		charge_ui_init();
		charge_ui_update(&v);
		v.soc = 63;
		v.mv = 4131;
		charge_ui_update(&v);
		charge_ui_notice("fastboot stopped: USB clocks off", 0xffff6a5aU);
		dump("out/preview/charge-63-notice.ppm");
	}

	/* The logo partition's ABL screens (tools/mksplash.py packs these): power-on, the boot scene without text; ABL's
	 * own fastboot, the stage of the Bergamota fastboot screen with an ink BOOTLOADER pill (Enxerto's has the leaf
	 * green FASTBOOT one) and fixed text on the panel, since ABL draws no state of its own. */
	{
		enum art_image num = art_ios_numerals();
		bootui_scene((FB_W - 1000) / 2, 1000, (FB_W - art_image_w(num)) / 2, 150, num);
		dump("out/preview/splash-poweron.ppm");
		art_ground(0, 0, FB_W, FB_H);
		art_image(num, (FB_W - art_image_w(num)) / 2, STAGE_NUM_Y, ID_WHITE);
		art_stage_front(STAGE_PORTRAIT_W, 0, FB_H);
		art_pill(FB_W / 2, STAGE_PILL_Y, ID_INK, ID_PAPER, "BOOTLOADER");
		art_text(ART_MONO30, 96, STAGE_PANEL_Y + 40, ID_PAPER, "QUALCOMM ABL FASTBOOT");
		art_text(ART_MONO22, 96, STAGE_PANEL_Y + 94, ID_LIME, "stock bootloader: Bergamota boots Enxerto from here");
		art_text(ART_MONO22, 96, STAGE_PANEL_Y + 130, STAGE_MUTED, "fastboot boot bergamota-fastboot.img");
		art_text_centered(ART_MONO22, FB_H - 118, ID_PAPER, "Hold Power 10 s to restart");
		dump("out/preview/splash-fastboot.ppm");
		charge_ui_splash();
		dump("out/preview/splash-charging.ppm");
	}

	/* ---- unit tests for charge_wanted, key suppression, and pmic ---- */
	{
		host_imem_rr = 0;
		charge_mode_reset();
		CHECK(charge_wanted(0) == 0);
		CHECK(charge_wanted(make_dtb("console=null")) == 0);
		CHECK(charge_wanted(make_dtb("console=null androidboot.mode=charger")) == 1);
		CHECK(!strcmp(charge_mode_how(), "mode=charger"));

		/* bergamota-fastboot.img + ABL appending androidboot.mode=charger must NOT enter charging */
		charge_mode_reset();
		CHECK(charge_wanted(make_dtb("console=null bergamota.fastboot=1 androidboot.mode=charger")) == 0);
		CHECK(charge_wanted(make_dtb("androidboot.mode=charger bergamota.fastboot=1")) == 0);
		/* bergamota.fastboot=0 or =10 still allows charger */
		CHECK(charge_wanted(make_dtb("console=null bergamota.fastboot=0 androidboot.mode=charger")) == 1);
		CHECK(charge_wanted(make_dtb("console=null bergamota.fastboot=10 androidboot.mode=charger")) == 1);
		/* explicit bergamota.charge=1 overrides bergamota.fastboot=1; =0 forbids it */
		CHECK(charge_wanted(make_dtb("console=null bergamota.charge=1 bergamota.fastboot=1 androidboot.mode=charger")) == 1);
		CHECK(!strcmp(charge_mode_how(), "bergamota.charge"));
		CHECK(charge_wanted(make_dtb("console=null bergamota.charge=0 androidboot.mode=charger")) == 0);

		/* RR_BERGAMOTA prevents mode=charger non-destructively */
		host_imem_rr = 0x42455247U;
		CHECK(charge_wanted(make_dtb("console=null androidboot.mode=charger")) == 0);
		CHECK(host_imem_rr == 0x42455247U);
		CHECK(charge_wanted(make_dtb("console=null bergamota.charge=1")) == 1);
		host_imem_rr = 0;

		/* charge_keys_step: debounce + boot-held suppression for RESIN_N / KPDPWR_N */
		struct charge_keys k = { PMIC_KEY_ERR, 0, 0, 0, 0, 0 };
		CHECK(charge_keys_step(&k, 0) == 0);
		CHECK(charge_keys_step(&k, 0) == 0 && k.seeded && k.boot_held == 0);
		CHECK(charge_keys_step(&k, PMIC_KEY_VOLDN) == 0);	/* 1st sample: glitch ignored */
		CHECK(charge_keys_step(&k, 0) == 0);
		CHECK(charge_keys_step(&k, PMIC_KEY_VOLDN) == 0);
		CHECK(charge_keys_step(&k, PMIC_KEY_VOLDN) == CHG_KEY_VOLDN_DOWN);
		CHECK(charge_keys_step(&k, PMIC_KEY_VOLDN) == 0);	/* held: no re-trigger */
		CHECK(charge_keys_step(&k, 0) == 0);
		CHECK(charge_keys_step(&k, 0) == 0);
		CHECK(charge_keys_step(&k, PMIC_KEY_VOLDN) == 0);
		CHECK(charge_keys_step(&k, PMIC_KEY_VOLDN) == CHG_KEY_VOLDN_DOWN);

		/* Latched RESIN_N at boot: suppressed until cleanly released */
		k = (struct charge_keys){ PMIC_KEY_ERR, 0, 0, 0, 0, 0 };
		CHECK(charge_keys_step(&k, PMIC_KEY_VOLDN) == 0);
		CHECK(charge_keys_step(&k, PMIC_KEY_VOLDN) == 0);
		CHECK(k.seeded && k.boot_held == PMIC_KEY_VOLDN);
		/* Pressing Power while RESIN_N is still boot_held works */
		CHECK(charge_keys_step(&k, PMIC_KEY_VOLDN | PMIC_KEY_POWER) == 0);
		CHECK(charge_keys_step(&k, PMIC_KEY_VOLDN | PMIC_KEY_POWER) == (CHG_KEY_PWR_DOWN | CHG_KEY_PWR_HELD));
		CHECK(charge_keys_step(&k, PMIC_KEY_VOLDN) == 0);
		CHECK(charge_keys_step(&k, PMIC_KEY_VOLDN) == CHG_KEY_PWR_UP);
		CHECK(charge_keys_step(&k, 0) == 0);
		CHECK(charge_keys_step(&k, 0) == 0 && k.boot_held == 0);
		CHECK(charge_keys_step(&k, PMIC_KEY_VOLDN) == 0);
		CHECK(charge_keys_step(&k, PMIC_KEY_VOLDN) == CHG_KEY_VOLDN_DOWN);

		/* Power held at boot: no synthetic press and no false release blank */
		k = (struct charge_keys){ PMIC_KEY_ERR, 0, 0, 0, 0, 0 };
		CHECK(charge_keys_step(&k, PMIC_KEY_POWER) == 0);
		CHECK(charge_keys_step(&k, PMIC_KEY_POWER) == 0 && k.boot_held == PMIC_KEY_POWER);
		CHECK(charge_keys_step(&k, 0) == 0);
		CHECK(charge_keys_step(&k, 0) == 0 && k.boot_held == 0);

		test_pmic();
	}
	printf("host_test: %d checks, %d failures\n", checks, failures);
	return failures ? 1 : 0;
}
