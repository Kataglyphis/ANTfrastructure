// The parts of IREE's threading and proactor that upstream leaves out for WebAssembly, over Emscripten's pthreads.
#include <emscripten/threading.h>
#include <pthread.h>
#include <sched.h>
#include <stdlib.h>
#include <string.h>

#include "iree/base/internal/atomics.h"
#include "iree/base/threading/thread.h"

struct iree_thread_t {
  iree_atomic_ref_count_t ref_count;
  iree_allocator_t allocator;
  pthread_t handle;
  iree_thread_entry_t entry;
  void* entry_arg;
};

static void* start(void* param) {
  iree_thread_t* thread = (iree_thread_t*)param;
  return (void*)(intptr_t)thread->entry(thread->entry_arg);
}

iree_status_t iree_thread_create(iree_thread_entry_t entry, void* entry_arg, iree_thread_create_params_t params, iree_allocator_t allocator, iree_thread_t** out_thread) {
  if (params.create_suspended) return iree_make_status(IREE_STATUS_UNIMPLEMENTED, "a thread that starts suspended");
  iree_thread_t* thread = NULL;
  IREE_RETURN_IF_ERROR(iree_allocator_malloc(allocator, sizeof(*thread), (void**)&thread));
  iree_atomic_ref_count_init(&thread->ref_count);
  thread->allocator = allocator;
  thread->entry = entry;
  thread->entry_arg = entry_arg;
  const int code = pthread_create(&thread->handle, NULL, start, thread);
  if (code) {
    iree_allocator_free(allocator, thread);
    return iree_make_status(IREE_STATUS_INTERNAL, "pthread_create: %s", strerror(code));
  }
  *out_thread = thread;
  return iree_ok_status();
}

void iree_thread_release(iree_thread_t* thread) {
  if (!thread || iree_atomic_ref_count_dec(&thread->ref_count) != 1) return;
  pthread_join(thread->handle, NULL);
  iree_allocator_free(thread->allocator, thread);
}

void iree_thread_request_affinity(iree_thread_t* thread, iree_thread_affinity_t affinity) {}

void iree_thread_yield(void) { sched_yield(); }

// The proactor's imports: a CPU run has no completions or timers from the page.
static _Atomic uint32_t wakes;
uint32_t iree_async_js_import_ring_drain(void* buffer, uint32_t capacity) { return 0; }
uint32_t iree_async_js_import_poll_wait(int64_t timeout_ns) { return emscripten_futex_wait(&wakes, wakes, timeout_ns / 1e6) ? 1 : 0; }
void iree_async_js_import_timer_start(uint32_t token, int64_t deadline_ns) { abort(); }
uint32_t iree_async_js_import_timer_cancel(uint32_t token) { return 0; }
void iree_async_js_import_wake(void) {
  ++wakes;
  emscripten_futex_wake(&wakes, INT32_MAX);
}
void iree_async_js_import_schedule_drain(void) { iree_async_js_import_wake(); }
