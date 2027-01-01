#ifndef HP1020_FFI_H
#define HP1020_FFI_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

void *hp1020_job_create(uint32_t density, bool economode);
int32_t hp1020_job_add_page(void *handle, const uint8_t *bitmap,
                            size_t bitmap_len, uint32_t width,
                            uint32_t height, size_t stride,
                            uint32_t paper, uint32_t copies, uint32_t resolution);
uint8_t *hp1020_job_finish(void *handle, size_t *length);
int32_t hp1020_wrap_acl(const char *acl_path, uint8_t **output, size_t *length);
int32_t hp1020_send_job(const char *host, uint16_t port, const char *acl_path,
                        const uint8_t *data, size_t length);
int32_t hp1020_initialize_printer(const char *host, uint16_t port, const char *acl_path);
void hp1020_job_destroy(void *handle);
void hp1020_buffer_free(uint8_t *buffer, size_t length);

#ifdef __cplusplus
}
#endif
#endif
