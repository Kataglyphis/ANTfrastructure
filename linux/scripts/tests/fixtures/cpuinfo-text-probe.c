// <Hardware|Revision> <length>: parses a value of that length and prints whether the byte after its buffer survived.
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CPUINFO_HARDWARE_VALUE_MAX 64
#define CPUINFO_REVISION_VALUE_MAX 9
#define cpuinfo_log_warning(...) (void)0
#define cpuinfo_log_debug(...) (void)0

struct texts {
  char hardware[CPUINFO_HARDWARE_VALUE_MAX], after_hardware, revision[CPUINFO_REVISION_VALUE_MAX], after_revision;
};

int main(int argc, char** argv) {
  if (argc != 3) return 2;
  struct texts texts, *state = &texts;
  memset(&texts, '#', sizeof texts);
  const char* line_start = argv[1];
  const size_t key_length = 8;
  char value_start[100];
  memset(value_start, 'x', sizeof value_start);
  const char* value_end = value_start + atoi(argv[2]);
  if (0) {
#include TEXT_PARSE
  unknown:
    return 3;
  }
  puts(texts.after_hardware == '#' && texts.after_revision == '#' ? "inside" : "past the buffer");
  return 0;
}
