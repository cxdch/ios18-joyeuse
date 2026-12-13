/*
 * bergamotagrowroot [--apply] [MIB]: grow the mounted iOS root (HFS+ on ufsroot0 = the whole userdata partition) with
 * the HFSIOC_RESIZE_VOLUME fsctl (hfs_extendfs in bsd/bergamota_hfs). Dry run unless --apply.
 * The block device reports the WHOLE partition, but its last blocks hold the persistent console log ring (patch 0047,
 * 4 MiB + header) and the UFS self-test area before it: the volume must end before them, so the target is capped at
 * userdata_mib() - RESERVE_MIB (queried via DKIOCGETBLOCKSIZE/DKIOCGETBLOCKCOUNT on /dev/ufsroot0 with fallback to
 * USERDATA_MIB = 54791 MiB).
 * Default target = that cap. Back up first; the user confirms before --apply (it rewrites the volume header and bitmap).
 */
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mount.h>
#include <unistd.h>
#if defined(__APPLE__) && defined(__has_include)
#if __has_include(<sys/disk.h>)
#include <sys/disk.h>
#endif
#endif
int fsctl(const char *, unsigned long, void *, unsigned int);   /* libSystem; no iOS SDK header */

#define USERDATA_MIB	54791ull	/* fallback if /dev/ufsroot0 ioctl is unavailable */
#define RESERVE_MIB	64ull		/* log ring (4 MiB + 4 KiB), self-test area, margin */
#define HFSIOC_RESIZE_VOLUME	_IOW('h', 2, u_int64_t)
#ifndef DKIOCGETBLOCKSIZE
#define DKIOCGETBLOCKSIZE	_IOR('d', 24, uint32_t)
#endif
#ifndef DKIOCGETBLOCKCOUNT
#define DKIOCGETBLOCKCOUNT	_IOR('d', 25, uint64_t)
#endif

static uint64_t
userdata_mib(void)
{
	int fd = open("/dev/ufsroot0", O_RDONLY);
	if (fd < 0)
		fd = open("/dev/rufsroot0", O_RDONLY);
	if (fd < 0)
		return USERDATA_MIB;
	uint32_t bsz = 0;
	uint64_t bcnt = 0;
	int ok = ioctl(fd, DKIOCGETBLOCKSIZE, &bsz) == 0 &&
	    ioctl(fd, DKIOCGETBLOCKCOUNT, &bcnt) == 0;
	close(fd);
	if (!ok || bsz == 0 || bcnt == 0 || bcnt > UINT64_MAX / bsz)
		return USERDATA_MIB;
	uint64_t mib = (bcnt * bsz) >> 20;
	return mib > RESERVE_MIB ? mib : USERDATA_MIB;
}

int
main(int argc, char **argv)
{
	int apply = argc > 1 && strcmp(argv[1], "--apply") == 0;
	const char *arg = argc > 1 + apply ? argv[1 + apply] : NULL;
	uint64_t ud_mib = userdata_mib();
	uint64_t cap = (ud_mib - RESERVE_MIB) << 20;
	uint64_t want = arg ? strtoull(arg, NULL, 10) << 20 : cap;
	struct statfs st;
	if (statfs("/", &st) != 0) {
		perror("statfs /");
		return 1;
	}
	uint64_t cur = (uint64_t)st.f_blocks * st.f_bsize;
	printf("root: %s on %s, %llu MiB (%llu MiB free), block %u\n", st.f_fstypename, st.f_mntfromname,
	    (unsigned long long)(cur >> 20), (unsigned long long)(((uint64_t)st.f_bavail * st.f_bsize) >> 20),
	    st.f_bsize);
	printf("target: %llu MiB (cap %llu MiB = userdata %llu - reserve %llu)\n",
	    (unsigned long long)(want >> 20), (unsigned long long)(cap >> 20),
	    (unsigned long long)ud_mib, (unsigned long long)RESERVE_MIB);
	if (strcmp(st.f_fstypename, "hfs") != 0 || strcmp(st.f_mntfromname, "/dev/ufsroot0") != 0) {
		fprintf(stderr, "not the HFS root on /dev/ufsroot0: refusing\n");
		return 1;
	}
	if (want > cap || want <= cur) {
		fprintf(stderr, "target must be above the current size and at most the cap: refusing\n");
		return 1;
	}
	want -= want % st.f_bsize;
	if (!apply) {
		printf("dry run (add --apply to resize)\n");
		return 0;
	}
	if (fsctl("/", HFSIOC_RESIZE_VOLUME, &want, 0) != 0) {
		fprintf(stderr, "HFSIOC_RESIZE_VOLUME: %s\n", strerror(errno));
		return 1;
	}
	statfs("/", &st);
	printf("resized: %llu MiB (%llu MiB free)\n",
	    (unsigned long long)(((uint64_t)st.f_blocks * st.f_bsize) >> 20),
	    (unsigned long long)(((uint64_t)st.f_bavail * st.f_bsize) >> 20));
	return 0;
}
