// Runs one compiled IREE module from JavaScript. Every call returns at once; iw_state says when its work has ended.
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>

#include "iree/async/notification.h"
#include "iree/async/operations/scheduling.h"
#include "iree/async/operations/semaphore.h"
#include "iree/async/proactor.h"
#include "iree/async/util/proactor_pool.h"
#include "iree/hal/local/executable_plugin_manager.h"
#include "iree/hal/local/loaders/system_library_loader.h"
#include "iree/modules/hal/types.h"
#include "iree/runtime/api.h"
#ifdef __EMSCRIPTEN_PTHREADS__
#include <emscripten.h>
#include <emscripten/proxying.h>
#include <emscripten/threading.h>
#include <pthread.h>
#include "iree/hal/drivers/local_task/task_device.h"
#include "iree/task/api.h"
#else
#include "iree/hal/drivers/local_sync/sync_device.h"
#include "iree/hal/drivers/webgpu/webgpu_device.h"
#endif

#define EXPORT __attribute__((used, visibility("default")))
#define MAX_RESULTS 8

typedef struct {
  iree_runtime_instance_t* instance;
  iree_async_proactor_pool_t* pool;
  iree_hal_device_t* device;
  iree_runtime_session_t* session;
  iree_vm_function_t function;
  iree_hal_semaphore_t* timeline;
  uint64_t epoch;
  iree_hal_buffer_view_t* views[MAX_RESULTS];
  uint8_t* bytes[MAX_RESULTS];
  iree_host_size_t result_count;
  // What the call that is under way was given.
  struct { uint32_t gpu, threads; uint8_t* data; size_t length; const uint32_t* dims; size_t rank; } call;
  _Atomic int outcome;
  char message[2048];
} web_t;

static web_t web;

// 1, or the negative code of a failure whose text iw_message gives.
static int outcome(iree_status_t status) {
  if (iree_status_is_ok(status)) return 1;
  iree_host_size_t length = 0;
  iree_status_format(status, sizeof(web.message), web.message, &length);
  web.message[sizeof(web.message) - 1] = 0;
  const int code = (int)iree_status_code(status);
  iree_status_ignore(status);
  return -code;
}

// Upstream's browser proactor lacks notifications and semaphore waits. The CPU's memory pool signals; one thread cannot wait, so the caller's count is enough.
static iree_status_t create_notification(iree_async_proactor_t* proactor, iree_async_notification_flags_t flags, iree_async_notification_t** out_notification) {
  iree_async_notification_t* notification = NULL;
  IREE_RETURN_IF_ERROR(iree_allocator_malloc(proactor->allocator, sizeof(*notification), (void**)&notification));
  iree_atomic_ref_count_init(&notification->ref_count);
  notification->proactor = proactor;
  notification->epoch_ptr = &notification->epoch;
  notification->flags = flags;
  *out_notification = notification;
  return iree_ok_status();
}

static void destroy_notification(iree_async_proactor_t* proactor, iree_async_notification_t* notification) { iree_allocator_free(proactor->allocator, notification); }

static void signal_notification(iree_async_proactor_t* proactor, iree_async_notification_t* notification, int32_t wake_count) {}

// And waits on semaphores, which the WebGPU queue submits before a transfer or a free. The wait completes through an empty operation, so from a poll.
typedef struct {
  iree_async_nop_operation_t end;
  iree_async_proactor_t* proactor;
  iree_async_semaphore_wait_operation_t* wait;
  iree_status_t status;
  iree_host_size_t open;
  iree_async_semaphore_timepoint_t timepoints[];
} waiter_t;

static iree_status_t (*submit_other)(iree_async_proactor_t* proactor, iree_async_operation_list_t operations);

static void wait_ended(void* user_data, iree_async_operation_t* operation, iree_status_t status, iree_async_completion_flags_t flags) {
  waiter_t* waiter = (waiter_t*)user_data;
  iree_async_operation_t* wait = &waiter->wait->base;
  status = iree_status_join(waiter->status, status);
  iree_allocator_free(waiter->proactor->allocator, waiter);
  iree_async_operation_release_resources(wait);
  wait->completion_fn(wait->user_data, wait, status, flags);
}

static void wait_reached(void* user_data, iree_async_semaphore_timepoint_t* timepoint, iree_status_t status) {
  waiter_t* waiter = (waiter_t*)user_data;
  waiter->status = iree_status_join(waiter->status, status);
  if (--waiter->open) return;
  iree_async_operation_t* end = &waiter->end.base;
  iree_async_operation_list_t list = {&end, 1};
  IREE_IGNORE_ERROR(submit_other(waiter->proactor, list));
}

static iree_status_t submit_wait(iree_async_proactor_t* proactor, iree_async_semaphore_wait_operation_t* wait) {
  if (wait->mode != IREE_ASYNC_WAIT_MODE_ALL) return iree_make_status(IREE_STATUS_UNIMPLEMENTED, "a wait for any of several semaphores");
  waiter_t* waiter = NULL;
  IREE_RETURN_IF_ERROR(iree_allocator_malloc(proactor->allocator, sizeof(*waiter) + wait->count * sizeof(waiter->timepoints[0]), (void**)&waiter));
  iree_async_operation_initialize(&waiter->end.base, IREE_ASYNC_OPERATION_TYPE_NOP, IREE_ASYNC_OPERATION_FLAG_NONE, wait_ended, waiter);
  waiter->proactor = proactor;
  waiter->wait = wait;
  iree_async_operation_retain_resources(&wait->base);
  // The extra one keeps the end back until every semaphore has its timepoint.
  waiter->open = wait->count + 1;
  for (iree_host_size_t i = 0; i < wait->count; ++i) {
    waiter->timepoints[i].callback = wait_reached;
    waiter->timepoints[i].user_data = waiter;
    iree_status_t status = iree_async_semaphore_acquire_timepoint(wait->semaphores[i], wait->values[i], &waiter->timepoints[i]);
    if (!iree_status_is_ok(status)) wait_reached(waiter, NULL, status);
  }
  wait_reached(waiter, NULL, iree_ok_status());
  return iree_ok_status();
}

static iree_status_t submit(iree_async_proactor_t* proactor, iree_async_operation_list_t operations) {
  if (operations.count == 1 && operations.values[0]->type == IREE_ASYNC_OPERATION_TYPE_SEMAPHORE_WAIT) return submit_wait(proactor, (iree_async_semaphore_wait_operation_t*)operations.values[0]);
  return submit_other(proactor, operations);
}

static iree_status_t complete_proactor(void) {
  static iree_async_proactor_vtable_t vtable;
  iree_async_proactor_t* proactor = NULL;
  IREE_RETURN_IF_ERROR(iree_async_proactor_pool_get(web.pool, 0, &proactor));
  vtable = *proactor->vtable;
  vtable.create_notification = create_notification;
  vtable.destroy_notification = destroy_notification;
  vtable.notification_signal = signal_notification;
  submit_other = vtable.submit;
  vtable.submit = submit;
  proactor->vtable = &vtable;
  return iree_ok_status();
}

#ifdef __EMSCRIPTEN_PTHREADS__
static iree_status_t create_cpu(const iree_hal_device_create_params_t* params, uint32_t threads, iree_hal_executable_loader_t** loader, iree_hal_allocator_t* heap) {
  iree_task_topology_t topology;
  iree_task_topology_initialize_from_group_count(threads, &topology);
  iree_task_executor_options_t options;
  iree_task_executor_options_initialize(&options);
  options.worker_local_memory_size = 64 * 1024;
  iree_task_executor_t* executor = NULL;
  iree_status_t status = iree_task_executor_create(options, &topology, iree_allocator_system(), &executor);
  iree_task_topology_deinitialize(&topology);
  iree_hal_task_device_params_t device;
  iree_hal_task_device_params_initialize(&device);
  if (iree_status_is_ok(status)) status = iree_hal_task_device_create(IREE_SV("local-task"), &device, 1, &executor, 1, loader, heap, params, iree_allocator_system(), &web.device);
  iree_task_executor_release(executor);
  return status;
}
#else
static iree_status_t create_cpu(const iree_hal_device_create_params_t* params, uint32_t threads, iree_hal_executable_loader_t** loader, iree_hal_allocator_t* heap) {
  iree_hal_sync_device_params_t device;
  iree_hal_sync_device_params_initialize(&device);
  return iree_hal_sync_device_create(IREE_SV("local-sync"), &device, params, 1, loader, heap, iree_allocator_system(), &web.device);
}
#endif

static iree_status_t open_cpu(const iree_hal_device_create_params_t* params, uint32_t threads) {
  iree_allocator_t host = iree_allocator_system();
  iree_hal_executable_plugin_manager_t* plugins = NULL;
  iree_hal_executable_loader_t* loader = NULL;
  iree_hal_allocator_t* heap = NULL;
  iree_status_t status = iree_hal_executable_plugin_manager_create(0, host, &plugins);
  if (iree_status_is_ok(status)) status = iree_hal_system_library_loader_create(plugins, host, &loader);
  if (iree_status_is_ok(status)) status = iree_hal_allocator_create_heap(IREE_SV("local"), host, host, &heap);
  if (iree_status_is_ok(status)) status = create_cpu(params, threads, &loader, heap);
  iree_hal_allocator_release(heap);
  iree_hal_executable_loader_release(loader);
  iree_hal_executable_plugin_manager_release(plugins);
  return status;
}

static iree_status_t open_device(uint32_t gpu, uint32_t threads) {
  iree_allocator_t host = iree_allocator_system();
  iree_runtime_instance_options_t options;
  iree_runtime_instance_options_initialize(&options);
  IREE_RETURN_IF_ERROR(iree_runtime_instance_create(&options, host, &web.instance));
  IREE_RETURN_IF_ERROR(iree_async_proactor_pool_create(1, NULL, iree_async_proactor_pool_options_default(), host, &web.pool));
  IREE_RETURN_IF_ERROR(complete_proactor());
  iree_hal_device_create_params_t params = iree_hal_device_create_params_default();
  params.proactor_pool = web.pool;
  iree_status_t status = iree_ok_status();
#ifndef __EMSCRIPTEN_PTHREADS__
  if (gpu) status = iree_hal_webgpu_device_create(IREE_SV("webgpu"), gpu, IREE_HAL_WEBGPU_DEVICE_FLAG_NONE, &params, host, &web.device);
#endif
  if (!gpu) status = open_cpu(&params, threads);
  IREE_RETURN_IF_ERROR(status);
  return iree_hal_semaphore_create(web.device, IREE_HAL_QUEUE_AFFINITY_ANY, 0ull, IREE_HAL_SEMAPHORE_FLAG_DEFAULT, &web.timeline);
}

// The first export that takes fences: a plain MLIR function says so, and the ONNX importer appends $async to its name.
static iree_status_t find_function(void) {
  iree_vm_context_t* context = iree_runtime_session_context(web.session);
  iree_vm_module_t* module = iree_vm_context_module_at(context, iree_vm_context_module_count(context) - 1);
  const iree_host_size_t count = iree_vm_module_signature(module).export_function_count;
  for (iree_host_size_t i = 0; i < count; ++i) {
    IREE_RETURN_IF_ERROR(iree_vm_module_lookup_function_by_ordinal(module, IREE_VM_FUNCTION_LINKAGE_EXPORT, i, &web.function));
    iree_string_view_t model = iree_vm_function_lookup_attr_by_name(&web.function, IREE_SV("iree.abi.model"));
    if (iree_string_view_equal(model, IREE_SV("coarse-fences")) || iree_string_view_ends_with(iree_vm_function_name(&web.function), IREE_SV("$async"))) return iree_ok_status();
  }
  return iree_make_status(IREE_STATUS_INVALID_ARGUMENT, "every function waits inside the module; a browser needs one compiled with --iree-execution-model=async-external");
}

static iree_status_t load_module(const uint8_t* data, size_t length) {
  iree_runtime_session_options_t options;
  iree_runtime_session_options_initialize(&options);
  IREE_RETURN_IF_ERROR(iree_runtime_session_create_with_device(web.instance, &options, web.device, iree_allocator_system(), &web.session));
  IREE_RETURN_IF_ERROR(iree_runtime_session_append_bytecode_module_from_memory(web.session, iree_make_const_byte_span(data, length), iree_allocator_null()));
  return find_function();
}

static void drop_results(void) {
  for (iree_host_size_t i = 0; i < web.result_count; ++i) {
    iree_hal_buffer_view_release(web.views[i]);
    iree_allocator_free(iree_allocator_system(), web.bytes[i]);
    web.views[i] = NULL;
    web.bytes[i] = NULL;
  }
  web.result_count = 0;
}

static iree_hal_semaphore_list_t at(uint64_t* value) {
  iree_hal_semaphore_list_t list = {1, &web.timeline, value};
  return list;
}

static iree_status_t import_memory(iree_hal_memory_access_t access, iree_io_file_access_t file_access, void* data, iree_host_size_t length, iree_hal_file_t** out_file) {
  iree_io_file_handle_t* handle = NULL;
  IREE_RETURN_IF_ERROR(iree_io_file_handle_wrap_host_allocation(file_access, iree_make_byte_span(data, length), iree_io_file_handle_release_callback_null(), iree_allocator_system(), &handle));
  iree_status_t status = iree_hal_file_import(web.device, IREE_HAL_QUEUE_AFFINITY_ANY, access, handle, IREE_HAL_EXTERNAL_FILE_FLAG_NONE, out_file);
  iree_io_file_handle_release(handle);
  return status;
}

static iree_status_t upload(void* data, iree_host_size_t length, iree_host_size_t rank, const iree_hal_dim_t* shape, iree_hal_buffer_view_t** out_view) {
  iree_hal_buffer_params_t params = {0};
  params.usage = IREE_HAL_BUFFER_USAGE_DEFAULT;
  params.access = IREE_HAL_MEMORY_ACCESS_ALL;
  params.type = IREE_HAL_MEMORY_TYPE_DEVICE_LOCAL;
  iree_hal_buffer_t* buffer = NULL;
  IREE_RETURN_IF_ERROR(iree_hal_allocator_allocate_buffer(iree_hal_device_allocator(web.device), params, length, &buffer));
  iree_hal_file_t* file = NULL;
  iree_status_t status = import_memory(IREE_HAL_MEMORY_ACCESS_READ, IREE_IO_FILE_ACCESS_READ, data, length, &file);
  uint64_t from = web.epoch, to = web.epoch + 1;
  if (iree_status_is_ok(status)) status = iree_hal_device_queue_read(web.device, IREE_HAL_QUEUE_AFFINITY_ANY, at(&from), at(&to), file, 0, buffer, 0, length, IREE_HAL_READ_FLAG_NONE);
  if (iree_status_is_ok(status)) web.epoch = to;
  if (iree_status_is_ok(status)) status = iree_hal_buffer_view_create(buffer, rank, shape, IREE_HAL_ELEMENT_TYPE_FLOAT_32, IREE_HAL_ENCODING_TYPE_DENSE_ROW_MAJOR, iree_allocator_system(), out_view);
  iree_hal_file_release(file);
  iree_hal_buffer_release(buffer);
  return status;
}

static iree_status_t push_fence(iree_vm_list_t* list, uint64_t value) {
  iree_hal_fence_t* fence = NULL;
  IREE_RETURN_IF_ERROR(iree_hal_fence_create_at(web.timeline, value, iree_allocator_system(), &fence));
  iree_vm_ref_t ref = iree_hal_fence_move_ref(fence);
  return iree_vm_list_push_ref_move(list, &ref);
}

static iree_status_t invoke(iree_hal_buffer_view_t* input, iree_vm_list_t* arguments, iree_vm_list_t* results) {
  iree_vm_ref_t ref = iree_hal_buffer_view_retain_ref(input);
  IREE_RETURN_IF_ERROR(iree_vm_list_push_ref_move(arguments, &ref));
  IREE_RETURN_IF_ERROR(push_fence(arguments, web.epoch));
  IREE_RETURN_IF_ERROR(push_fence(arguments, web.epoch + 1));
  IREE_RETURN_IF_ERROR(iree_vm_invoke(iree_runtime_session_context(web.session), web.function, IREE_VM_INVOCATION_FLAG_NONE, NULL, arguments, results, iree_allocator_system()));
  ++web.epoch;
  return iree_ok_status();
}

static iree_status_t download(iree_vm_list_t* results) {
  const iree_host_size_t count = iree_vm_list_size(results);
  if (count > MAX_RESULTS) return iree_make_status(IREE_STATUS_OUT_OF_RANGE, "%zu results, more than the %d this bridge returns", (size_t)count, MAX_RESULTS);
  for (iree_host_size_t i = 0; i < count; ++i) {
    iree_hal_buffer_view_t* view = iree_vm_list_get_buffer_view_retain(results, i);
    if (!view) return iree_make_status(IREE_STATUS_INVALID_ARGUMENT, "result %zu is not a tensor", (size_t)i);
    web.views[web.result_count++] = view;
    const iree_host_size_t length = (iree_host_size_t)iree_hal_buffer_view_byte_length(view);
    IREE_RETURN_IF_ERROR(iree_allocator_malloc(iree_allocator_system(), length ? length : 1, (void**)&web.bytes[i]));
    iree_hal_file_t* file = NULL;
    IREE_RETURN_IF_ERROR(import_memory(IREE_HAL_MEMORY_ACCESS_WRITE | IREE_HAL_MEMORY_ACCESS_DISCARD, IREE_IO_FILE_ACCESS_WRITE, web.bytes[i], length, &file));
    uint64_t from = web.epoch, to = web.epoch + 1;
    iree_status_t status = iree_hal_device_queue_write(web.device, IREE_HAL_QUEUE_AFFINITY_ANY, at(&from), at(&to), iree_hal_buffer_view_buffer(view), 0, file, 0, length, IREE_HAL_WRITE_FLAG_NONE);
    iree_hal_file_release(file);
    IREE_RETURN_IF_ERROR(status);
    web.epoch = to;
  }
  return iree_ok_status();
}

static iree_status_t run(float* data, size_t length, const uint32_t* dims, size_t rank) {
  iree_hal_dim_t shape[8];
  if (rank > IREE_ARRAYSIZE(shape)) return iree_make_status(IREE_STATUS_OUT_OF_RANGE, "rank %zu", rank);
  for (size_t i = 0; i < rank; ++i) shape[i] = dims[i];
  drop_results();
  iree_hal_buffer_view_t* input = NULL;
  iree_vm_list_t* arguments = NULL;
  iree_vm_list_t* results = NULL;
  iree_status_t status = upload(data, length * sizeof(float), rank, shape, &input);
  if (iree_status_is_ok(status)) status = iree_vm_list_create(iree_vm_make_undefined_type_def(), 3, iree_allocator_system(), &arguments);
  if (iree_status_is_ok(status)) status = iree_vm_list_create(iree_vm_make_undefined_type_def(), MAX_RESULTS, iree_allocator_system(), &results);
  if (iree_status_is_ok(status)) status = invoke(input, arguments, results);
  if (iree_status_is_ok(status)) status = download(results);
  iree_hal_buffer_view_release(input);
  iree_vm_list_release(arguments);
  iree_vm_list_release(results);
  return status;
}

static iree_status_t poll_proactor(void) {
  iree_async_proactor_t* proactor = NULL;
  IREE_RETURN_IF_ERROR(iree_async_proactor_pool_get(web.pool, 0, &proactor));
  iree_host_size_t completed = 0;
  iree_status_t status = iree_async_proactor_poll(proactor, iree_immediate_timeout(), &completed);
  return iree_status_is_deadline_exceeded(status) ? (iree_status_ignore(status), iree_ok_status()) : status;
}

static void open_job(void* unused) { web.outcome = outcome(open_device(web.call.gpu, web.call.threads)); }

static void load_job(void* unused) {
  const int code = outcome(load_module(web.call.data, web.call.length));
  // The runtime drops the linker's reason and says only that no loader takes the format.
  const char* reason = code < 0 ? dlerror() : NULL;
  const size_t used = strlen(web.message);
  if (reason) snprintf(web.message + used, sizeof(web.message) - used, " (%s)", reason);
  web.outcome = code;
}

static void close_job(void* unused) {
  drop_results();
  iree_hal_semaphore_release(web.timeline);
  iree_runtime_session_release(web.session);
  iree_hal_device_release(web.device);
  iree_async_proactor_pool_release(web.pool);
  iree_runtime_instance_release(web.instance);
  memset(&web, 0, sizeof(web));
  web.outcome = 1;
}

#ifdef __EMSCRIPTEN_PTHREADS__
// One thread owns the runtime: the caller never blocks, and only a thread other than the main one can load kernels while workers sleep.
static void* own(void* unused) { emscripten_exit_with_live_runtime(); }

static void tell(void* unused) { EM_ASM({ Module['changed'](); }); }

static void work(void* job) {
  ((void (*)(void*))job)(NULL);
  emscripten_proxy_async(emscripten_proxy_get_system_queue(), emscripten_main_runtime_thread_id(), tell, NULL);
}

static int start(void (*job)(void*)) {
  static pthread_t owner;
  if (!owner && pthread_create(&owner, NULL, own, NULL)) return 1;
  web.outcome = 0;
  return !emscripten_proxy_async(emscripten_proxy_get_system_queue(), owner, work, job);
}

static void run_job(void* unused) {
  iree_status_t status = run((float*)web.call.data, web.call.length, web.call.dims, web.call.rank);
  if (iree_status_is_ok(status)) status = iree_hal_semaphore_wait(web.timeline, web.epoch, iree_infinite_timeout(), IREE_ASYNC_WAIT_FLAG_NONE);
  web.outcome = outcome(status);
}

EXPORT int iw_state(void) { return web.outcome; }
#else
static int start(void (*job)(void*)) {
  job(NULL);
  return 0;
}

static void run_job(void* unused) { web.outcome = outcome(run((float*)web.call.data, web.call.length, web.call.dims, web.call.rank)); }

// 1 when the last call's work has ended, 0 while it goes on, else the negative status code.
EXPORT int iw_state(void) {
  uint64_t value = 0;
  if (web.outcome != 1 || !web.timeline) return web.outcome;
  const int code = outcome(iree_hal_semaphore_query(web.timeline, &value));
  return code < 0 ? code : value >= web.epoch;
}
#endif

// Opens the GPUDevice behind this handle, or for 0 the CPU with that many threads.
EXPORT int iw_open(uint32_t gpu, uint32_t threads) {
  web.call.gpu = gpu;
  web.call.threads = threads;
  return start(open_job);
}

// Loads a module from memory that stays in place until iw_close.
EXPORT int iw_load(uint8_t* data, size_t length) {
  web.call.data = data;
  web.call.length = length;
  return start(load_job);
}

// Runs over floats and dimensions that stay in place until the run has ended.
EXPORT int iw_run(float* data, size_t length, const uint32_t* dims, size_t rank) {
  web.call.data = (uint8_t*)data;
  web.call.length = length;
  web.call.dims = dims;
  web.call.rank = rank;
  return start(run_job);
}

EXPORT int iw_close(void) { return start(close_job); }

// Hands completions that JavaScript queued to their operations.
EXPORT int iw_poll(void) { return web.pool ? outcome(poll_proactor()) : 1; }

EXPORT const char* iw_message(void) { return web.message; }
EXPORT size_t iw_result_count(void) { return web.result_count; }
EXPORT size_t iw_result_rank(size_t i) { return iree_hal_buffer_view_shape_rank(web.views[i]); }
EXPORT uint32_t iw_result_dim(size_t i, size_t d) { return (uint32_t)iree_hal_buffer_view_shape_dim(web.views[i], d); }
EXPORT uint32_t iw_result_type(size_t i) { return iree_hal_buffer_view_element_type(web.views[i]); }
EXPORT uint8_t* iw_result_data(size_t i) { return web.bytes[i]; }
EXPORT size_t iw_result_bytes(size_t i) { return (size_t)iree_hal_buffer_view_byte_length(web.views[i]); }
