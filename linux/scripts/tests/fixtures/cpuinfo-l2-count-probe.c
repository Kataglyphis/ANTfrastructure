// <own|shared|none> <known> <late>: the cache pass over 4 cores; the table knows the first <known> L2s, sysfs the last <late> only in walk two.
#include <inttypes.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { CORES = 4 };
#define cpuinfo_log_error(...) fprintf(stderr, __VA_ARGS__)

struct cpuinfo_cache {
  uint32_t size, associativity, sets, partitions, line_size, flags, processor_start, processor_count;
};
struct cpuinfo_package {
  int unused;
};
struct cpuinfo_cluster {
  uint32_t processor_start, processor_count, core_start, core_count, cluster_id, vendor, uarch, midr;
  const struct cpuinfo_package* package;
};
struct cpuinfo_core {
  uint32_t processor_start, processor_count, core_id, vendor, uarch, midr;
  const struct cpuinfo_cluster* cluster;
  const struct cpuinfo_package* package;
};
struct cpuinfo_processor {
  uint32_t smt_id;
  int linux_id;
  const struct cpuinfo_core* core;
  const struct cpuinfo_cluster* cluster;
  const struct cpuinfo_package* package;
  struct {
    const struct cpuinfo_cache *l1i, *l1d, *l2, *l3;
  } cache;
};
struct cpuinfo_arm_linux_processor {
  uint32_t system_processor_id, package_leader_id, package_processor_count, vendor, uarch, midr, uarch_index, architecture_version;
};

static bool own_l2, in_sysfs;
static uint32_t known, late, asked;
static uint32_t cpuinfo_linux_read_sysfs_cache_size(uint32_t cpu, uint32_t level) {
  const bool first_walk = asked++ < CORES;
  return in_sysfs && cpu < CORES && level == 2 && !(first_walk && cpu >= CORES - late) ? 512 * 1024 : 0;
}
static bool cpuinfo_linux_is_l2_per_core(uint32_t cpu) { return cpu < CORES && own_l2; }
static void cpuinfo_arm_decode_cache(uint32_t uarch, uint32_t cores, uint32_t midr, const struct cpuinfo_package* chipset, uint32_t cluster,
                                     uint32_t version, struct cpuinfo_cache* l1i, struct cpuinfo_cache* l1d, struct cpuinfo_cache* l2,
                                     struct cpuinfo_cache* l3) {
  (void)cores, (void)midr, (void)chipset, (void)cluster, (void)version, (void)l3;
  if (uarch < known) *l2 = (struct cpuinfo_cache){.size = 256 * 1024, .associativity = 8, .sets = 512, .partitions = 1, .line_size = 64};
  *l1i = *l1d = (struct cpuinfo_cache){.size = 16 * 1024, .associativity = 4, .sets = 128, .partitions = 1, .line_size = 32};
}

int main(int argc, char** argv) {
  if (argc != 4) return 2;
  own_l2 = strcmp(argv[1], "own") == 0;
  in_sysfs = strcmp(argv[1], "none") != 0;
  known = (uint32_t)atoi(argv[2]), late = (uint32_t)atoi(argv[3]);
  const uint32_t valid_processors = CORES;
  const struct cpuinfo_package package = {0}, chipset = {0};
  struct cpuinfo_arm_linux_processor arm_linux_processors[CORES];
  struct cpuinfo_processor processors[CORES] = {{0}};
  struct cpuinfo_core cores[CORES];
  struct cpuinfo_cluster clusters[CORES];
  struct cpuinfo_cache l1i[CORES], l1d[CORES], *l2 = NULL, *l3 = NULL;
  const struct cpuinfo_processor* linux_cpu_to_processor_map[CORES];
  const struct cpuinfo_core* linux_cpu_to_core_map[CORES];
  uint32_t* linux_cpu_to_uarch_index_map = NULL;
  for (uint32_t i = 0; i < CORES; i++) {
    arm_linux_processors[i] =
        (struct cpuinfo_arm_linux_processor){.system_processor_id = i, .package_leader_id = i & ~1u, .package_processor_count = 2, .uarch = i};
  }
// Room behind each list, so an entry past its end is counted below and not lost in the heap.
#define calloc(count, size) calloc((count) + CORES, size)
#include CACHE_PASS
  uint32_t filled = 0;
  for (uint32_t i = 0; l2 != NULL && i < l2_count + CORES; i++) filled += l2[i].size != 0;
  (void)linux_cpu_to_processor_map, (void)linux_cpu_to_core_map;
  printf("%" PRIu32 " counted, %" PRIu32 " filled\n", l2_count, filled);
cleanup:
  free(l3);
  free(l2);
  return 0;
}
