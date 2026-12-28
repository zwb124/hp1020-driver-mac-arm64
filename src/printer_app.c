#define _DARWIN_C_SOURCE 1
#define _POSIX_C_SOURCE 200809L
#include <pappl/pappl.h>
#include <pappl/device.h>
#include <pappl/job.h>
#include <pappl/log.h>
#include <pappl/printer.h>
#include <pappl/system.h>
#include <cups/raster.h>

#include "hp1020_ffi.h"

#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

typedef struct {
  char host[256];
  unsigned port;
  char acl_path[1024];
} app_config_t;

typedef struct {
  void *engine_job;
  unsigned char *page;
  size_t page_bytes;
  unsigned width;
  unsigned height;
  size_t stride;
  unsigned next_y;
  bool failed;
} job_context_t;

static app_config_t g_config;

static bool
device_open(pappl_device_t *device, const char *uri, const char *name)
{
  (void)name;
  papplDeviceSetData(device, strdup(uri));
  return papplDeviceGetData(device) != NULL;
}

static void
device_close(pappl_device_t *device)
{
  free(papplDeviceGetData(device));
  papplDeviceSetData(device, NULL);
}

static ssize_t
device_read(pappl_device_t *device, void *buffer, size_t bytes)
{
  (void)device; (void)buffer; (void)bytes;
  return 0;
}

static ssize_t
device_write(pappl_device_t *device, const void *buffer, size_t bytes)
{
  (void)device; (void)buffer;
  return (ssize_t)bytes;
}

static pappl_preason_t
device_status(pappl_device_t *device)
{
  (void)device;
  return 0;
}

static char *
device_id(pappl_device_t *device, char *buffer, size_t bufsize)
{
  (void)device;
  snprintf(buffer, bufsize, "MFG:HP;MDL:LaserJet 1020;CMD:PJL,ACL;CLS:PRINTER;");
  return buffer;
}

static unsigned
paper_code(const char *name)
{
  if (!name) return 9;
  if (!strcmp(name, "na_letter_8.5x11in")) return 1;
  if (!strcmp(name, "na_legal_8.5x14in")) return 5;
  if (!strcmp(name, "na_executive_7.25x10.5in")) return 7;
  if (!strcmp(name, "iso_a5_148x210mm")) return 11;
  if (!strcmp(name, "jis_b5_182x257mm")) return 13;
  return 9; // A4 default
}

static bool
raster_start_job(pappl_job_t *job, pappl_pr_options_t *options, pappl_device_t *device)
{
  (void)options; (void)device;
  job_context_t *ctx = calloc(1, sizeof(*ctx));
  if (!ctx) return false;
  ctx->engine_job = hp1020_job_create(3, false);
  if (!ctx->engine_job) {
    free(ctx);
    return false;
  }
  papplJobSetData(job, ctx);
  papplLogJob(job, PAPPL_LOGLEVEL_INFO, "HP 1020 raster job started");
  return true;
}

static bool
raster_start_page(pappl_job_t *job, pappl_pr_options_t *options, pappl_device_t *device, unsigned page)
{
  (void)device; (void)page;
  job_context_t *ctx = papplJobGetData(job);
  if (!ctx || !ctx->engine_job) return false;

  cups_page_header2_t *h = &options->header;
  if (h->cupsBitsPerPixel != 1 || h->cupsBytesPerLine == 0 ||
      h->cupsWidth == 0 || h->cupsHeight == 0 ||
      h->cupsColorOrder != CUPS_ORDER_CHUNKED) {
    ctx->failed = true;
    papplLogJob(job, PAPPL_LOGLEVEL_ERROR, "Unsupported raster format: expected 1-bit chunked monochrome");
    return false;
  }

  free(ctx->page);
  ctx->width = h->cupsWidth;
  ctx->height = h->cupsHeight;
  ctx->stride = h->cupsBytesPerLine;
  if (ctx->stride < (ctx->width + 7u) / 8u ||
      ctx->height > SIZE_MAX / ctx->stride) { ctx->failed = true; return false; }
  ctx->page_bytes = ctx->stride * ctx->height;
  ctx->page = calloc(1, ctx->page_bytes);
  ctx->next_y = 0;
  ctx->failed = (ctx->page == NULL);
  return ctx->page != NULL;
}

static bool
raster_write_line(pappl_job_t *job, pappl_pr_options_t *options, pappl_device_t *device,
                  unsigned y, const unsigned char *line)
{
  (void)options; (void)device;
  job_context_t *ctx = papplJobGetData(job);
  if (!ctx || !ctx->page || !line || y >= ctx->height) { if (ctx) ctx->failed = true; return false; }
  memcpy(ctx->page + (size_t)y * ctx->stride, line, ctx->stride);
  if (y >= ctx->next_y) ctx->next_y = y + 1;
  return true;
}

static bool
raster_end_page(pappl_job_t *job, pappl_pr_options_t *options, pappl_device_t *device, unsigned page)
{
  (void)device; (void)page;
  job_context_t *ctx = papplJobGetData(job);
  if (!ctx || !ctx->page || ctx->next_y != ctx->height) { if (ctx) ctx->failed = true; return false; }

  unsigned resolution = (unsigned)options->printer_resolution[0];
  if (!resolution) resolution = (unsigned)options->header.HWResolution[0];
  if (!resolution) resolution = 600;

  int status = hp1020_job_add_page(ctx->engine_job, ctx->page, ctx->page_bytes,
                                   ctx->width, ctx->height, ctx->stride,
                                   paper_code(options->media.size_name),
                                   (unsigned)(options->copies > 0 ? options->copies : 1),
                                   resolution);
  free(ctx->page);
  ctx->page = NULL;
  ctx->page_bytes = 0;
  if (status != 0) {
    ctx->failed = true;
    papplLogJob(job, PAPPL_LOGLEVEL_ERROR, "ZjStream page conversion failed (%d)", status);
    return false;
  }
  return true;
}

static bool
raster_end_job(pappl_job_t *job, pappl_pr_options_t *options, pappl_device_t *device)
{
  (void)options; (void)device;
  job_context_t *ctx = papplJobGetData(job);
  if (!ctx || !ctx->engine_job) return false;
  if (ctx->failed || papplJobIsCanceled(job)) {
    hp1020_job_destroy(ctx->engine_job);
    free(ctx->page);
    free(ctx);
    papplJobSetData(job, NULL);
    return false;
  }

  size_t length = 0;
  uint8_t *bytes = hp1020_job_finish(ctx->engine_job, &length);
  ctx->engine_job = NULL;
  free(ctx->page);
  ctx->page = NULL;

  if (!bytes || !length) {
    free(ctx);
    papplJobSetData(job, NULL);
    papplLogJob(job, PAPPL_LOGLEVEL_ERROR, "Could not finalize ZjStream job");
    return false;
  }

  int status = hp1020_send_job(g_config.host, (uint16_t)g_config.port,
                               g_config.acl_path, bytes, length);
  hp1020_buffer_free(bytes, length);
  free(ctx);
  papplJobSetData(job, NULL);

  if (status != 0) {
    papplLogJob(job, PAPPL_LOGLEVEL_ERROR, "HP 1020 network transport failed (%d)", status);
    return false;
  }

  papplLogJob(job, PAPPL_LOGLEVEL_INFO, "HP 1020 job sent successfully");
  return true;
}

static void
fill_driver_data(pappl_pr_driver_data_t *data)
{
  memset(data, 0, sizeof(*data));
  data->rstartjob_cb = raster_start_job;
  data->rstartpage_cb = raster_start_page;
  data->rwriteline_cb = raster_write_line;
  data->rendpage_cb = raster_end_page;
  data->rendjob_cb = raster_end_job;
  snprintf(data->make_and_model, sizeof(data->make_and_model), "HP LaserJet 1020 Plus");
  data->kind = PAPPL_KIND_DOCUMENT;
  data->ppm = 10;
  data->color_supported = PAPPL_COLOR_MODE_MONOCHROME | PAPPL_COLOR_MODE_BI_LEVEL;
  data->color_default = PAPPL_COLOR_MODE_MONOCHROME;
  data->content_default = PAPPL_CONTENT_AUTO;
  data->orient_default = IPP_ORIENT_PORTRAIT;
  data->quality_default = IPP_QUALITY_NORMAL;
  data->scaling_default = PAPPL_SCALING_AUTO;
  data->raster_types = PAPPL_PWG_RASTER_TYPE_BLACK_1;
  data->force_raster_type = PAPPL_PWG_RASTER_TYPE_BLACK_1;
  data->duplex = PAPPL_DUPLEX_NONE;
  data->sides_supported = PAPPL_SIDES_ONE_SIDED;
  data->sides_default = PAPPL_SIDES_ONE_SIDED;
  data->num_resolution = 1;
  data->x_resolution[0] = data->y_resolution[0] = 600;
  data->x_default = data->y_default = 600;
  data->num_media = 6;
  data->media[0] = "iso_a4_210x297mm";
  data->media[1] = "na_letter_8.5x11in";
  data->media[2] = "na_legal_8.5x14in";
  data->media[3] = "na_executive_7.25x10.5in";
  data->media[4] = "iso_a5_148x210mm";
  data->media[5] = "jis_b5_182x257mm";
  data->media_default.size_width = 21000;
  data->media_default.size_length = 29700;
  data->media_default.left_margin = 500;
  data->media_default.right_margin = 500;
  data->media_default.top_margin = 500;
  data->media_default.bottom_margin = 500;
  snprintf(data->media_default.source, sizeof(data->media_default.source), "auto");
  snprintf(data->media_default.type, sizeof(data->media_default.type), "stationery");
  data->media_ready[0] = data->media_default;
  data->left_right = 500;
  data->bottom_top = 500;
  snprintf(data->media_default.size_name, sizeof(data->media_default.size_name), "iso_a4_210x297mm");
  data->num_source = 1;
  data->source[0] = "auto";
  data->num_type = 1;
  data->type[0] = "stationery";
}

static bool
driver_callback(pappl_system_t *system, const char *driver_name, const char *device_uri,
                const char *device_id_value, pappl_pr_driver_data_t *driver_data,
                ipp_t **driver_attrs, void *data)
{
  (void)system; (void)device_uri; (void)device_id_value; (void)data;
  if (driver_attrs) *driver_attrs = NULL;
  if (strcmp(driver_name, "hp1020") != 0 || !driver_data) return false;
  fill_driver_data(driver_data);
  return true;
}

static void
usage(const char *name)
{
  fprintf(stderr, "Usage: %s --host IP --port 9100 --acl /path/to/hp1020.acl [--state DIR] [--ipp-port PORT]\n", name);
}

int
main(int argc, char *argv[])
{
  const char *state_dir = "/Library/Application Support/HP1020Printer";
  int ipp_port = 0;

  for (int i = 1; i < argc; i++) {
    if (!strcmp(argv[i], "--host") && i + 1 < argc) {
      snprintf(g_config.host, sizeof(g_config.host), "%s", argv[++i]);
    } else if (!strcmp(argv[i], "--port") && i + 1 < argc) {
      g_config.port = (unsigned)strtoul(argv[++i], NULL, 10);
    } else if (!strcmp(argv[i], "--acl") && i + 1 < argc) {
      snprintf(g_config.acl_path, sizeof(g_config.acl_path), "%s", argv[++i]);
    } else if (!strcmp(argv[i], "--state") && i + 1 < argc) {
      state_dir = argv[++i];
    } else if (!strcmp(argv[i], "--ipp-port") && i + 1 < argc) {
      ipp_port = atoi(argv[++i]);
    } else {
      usage(argv[0]);
      return 2;
    }
  }

  if (!g_config.host[0] || !g_config.port || !g_config.acl_path[0] ||
      access(g_config.acl_path, R_OK) != 0) {
    usage(argv[0]);
    return 2;
  }

  if (mkdir(state_dir, 0755) != 0 && errno != EEXIST) {
    perror("mkdir state");
    return 1;
  }

  papplDeviceAddScheme("hp1020", PAPPL_DEVTYPE_CUSTOM_NETWORK, NULL,
                       device_open, device_close, device_read, device_write,
                       device_status, device_id);

  char device_uri[512];
  snprintf(device_uri, sizeof(device_uri), "hp1020://%s:%u", g_config.host, g_config.port);

  pappl_system_t *system = papplSystemCreate(
      PAPPL_SOPTIONS_NONE,
      "HP LaserJet 1020 Printer Application", ipp_port, NULL,
      state_dir, NULL, PAPPL_LOGLEVEL_INFO, NULL, false);
  if (!system) {
    fprintf(stderr, "Unable to create PAPPL system\n");
    return 1;
  }

  // PAPPL does not start accepting IPP connections until listeners are added.
  if (!papplSystemAddListeners(system, NULL)) {
    fprintf(stderr, "Unable to add PAPPL network listeners\n");
    papplSystemDelete(system);
    return 1;
  }

  pappl_pr_driver_t driver = {
    "hp1020",
    "HP LaserJet 1020 Plus",
    "MFG:HP;MDL:LaserJet 1020 Plus;CMD:PJL,ACL;CLS:PRINTER;",
    NULL
  };
  papplSystemSetPrinterDrivers(system, 1, &driver, NULL, NULL, driver_callback, NULL);

  pappl_printer_t *printer = papplPrinterCreate(
      system, 1, "HP LaserJet 1020 Plus", "hp1020",
      "MFG:HP;MDL:LaserJet 1020 Plus;CMD:PJL,ACL;CLS:PRINTER;",
      device_uri);
  if (!printer) {
    fprintf(stderr, "Unable to create PAPPL printer\n");
    papplSystemDelete(system);
    return 1;
  }

  papplPrinterSetLocation(printer, "Network");
  papplSystemRun(system);
  papplSystemDelete(system);
  return 0;
}
