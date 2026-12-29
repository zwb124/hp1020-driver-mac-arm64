#define _DARWIN_C_SOURCE 1
#define _POSIX_C_SOURCE 200809L
#include <pappl/pappl.h>
#include <pappl/device.h>
#include <pappl/job.h>
#include <pappl/log.h>
#include <pappl/printer.h>
#include <pappl/system.h>
#include <cups/raster.h>
#include <cups/http.h>
#include <sys/socket.h>

#include "hp1020_ffi.h"

#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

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

static char g_acl_path[1024];

static bool
network_device_open(pappl_device_t *device, const char *uri, const char *name)
{
  (void)name;
  papplDeviceSetData(device, strdup(uri));
  return papplDeviceGetData(device) != NULL;
}

static void
network_device_close(pappl_device_t *device)
{
  free(papplDeviceGetData(device));
  papplDeviceSetData(device, NULL);
}

static ssize_t
network_device_read(pappl_device_t *device, void *buffer, size_t bytes)
{
  (void)device; (void)buffer; (void)bytes;
  return 0;
}

static ssize_t
network_device_write(pappl_device_t *device, const void *buffer, size_t bytes)
{
  (void)device; (void)buffer;
  return (ssize_t)bytes;
}

static pappl_preason_t
network_device_status(pappl_device_t *device)
{
  (void)device;
  return 0;
}

static char *
network_device_id(pappl_device_t *device, char *buffer, size_t bufsize)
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
device_write_all(pappl_device_t *device, const uint8_t *buffer, size_t length)
{
  size_t offset = 0;
  while (offset < length) {
    ssize_t count = papplDeviceWrite(device, buffer + offset, length - offset);
    if (count <= 0) return false;
    offset += (size_t)count;
  }
  papplDeviceFlush(device);
  return true;
}

static bool
parse_socket_uri(const char *uri, char *host, size_t host_size, uint16_t *port)
{
  const char *authority;
  const char *end;
  const char *port_text = NULL;
  size_t host_length;
  unsigned long parsed_port = 9100;

  if (strncmp(uri, "socket://", 9) != 0) return false;
  authority = uri + 9;
  end = strpbrk(authority, "/?#");
  if (!end) end = authority + strlen(authority);

  if (*authority == '[') {
    const char *close = memchr(authority, ']', (size_t)(end - authority));
    if (!close) return false;
    host_length = (size_t)(close - authority - 1);
    if (close + 1 < end && close[1] == ':') port_text = close + 2;
    authority++;
  } else {
    const char *colon = NULL;
    for (const char *p = authority; p < end; p++) if (*p == ':') colon = p;
    if (colon) {
      host_length = (size_t)(colon - authority);
      port_text = colon + 1;
    } else {
      host_length = (size_t)(end - authority);
    }
  }

  if (!host_length || host_length >= host_size) return false;
  memcpy(host, authority, host_length);
  host[host_length] = '\0';
  if (port_text) {
    char *tail = NULL;
    parsed_port = strtoul(port_text, &tail, 10);
    if (tail == port_text || (tail < end && *tail != '/') || parsed_port == 0 || parsed_port > 65535) return false;
  }
  *port = (uint16_t)parsed_port;
  return true;
}

static bool
raster_end_job(pappl_job_t *job, pappl_pr_options_t *options, pappl_device_t *device)
{
  (void)options;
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

  pappl_printer_t *printer = papplJobGetPrinter(job);
  const char *device_uri = printer ? papplPrinterGetDeviceURI(printer) : NULL;
  int status = 0;

  if (!device_uri || !*device_uri) {
    status = -30;
  } else if (!strncmp(device_uri, "socket://", 9)) {
    char host[256];
    uint16_t port = 9100;
    if (!parse_socket_uri(device_uri, host, sizeof(host), &port)) {
      status = -31;
    } else {
      status = hp1020_send_job(host, port, g_acl_path, bytes, length);
    }
  } else if (!strncmp(device_uri, "usb://", 6)) {
    uint8_t *firmware = NULL;
    size_t firmware_length = 0;
    status = hp1020_wrap_acl(g_acl_path, &firmware, &firmware_length);
    if (status == 0 && (!device || !device_write_all(device, firmware, firmware_length))) status = -32;
    if (firmware) hp1020_buffer_free(firmware, firmware_length);
    if (status == 0) {
      sleep(5);
      if (!device_write_all(device, bytes, length)) status = -33;
    }
  } else {
    status = -34;
  }

  hp1020_buffer_free(bytes, length);
  free(ctx);
  papplJobSetData(job, NULL);
  if (status != 0) {
    papplLogJob(job, PAPPL_LOGLEVEL_ERROR, "HP 1020 transport failed (%d) for %s", status, device_uri ? device_uri : "(none)");
    return false;
  }
  papplLogJob(job, PAPPL_LOGLEVEL_INFO, "HP 1020 job sent successfully via %s", device_uri);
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


typedef struct {
  pappl_client_t *client;
} setup_device_data_t;

static bool
setup_device_cb(const char *device_info, const char *device_uri,
                const char *device_id, void *data)
{
  setup_device_data_t *setup = data;
  pappl_client_t *client = setup->client;
  papplClientHTMLPuts(client, "<option value=\"");
  papplClientHTMLEscape(client, device_uri, strlen(device_uri));
  papplClientHTMLPuts(client, "|");
  papplClientHTMLEscape(client, device_id ? device_id : "", strlen(device_id ? device_id : ""));
  papplClientHTMLPuts(client, "\">");
  papplClientHTMLEscape(client, device_info, strlen(device_info));
  papplClientHTMLPuts(client, "</option>\n");
  return false;
}

static bool
setup_page(pappl_client_t *client, void *data)
{
  pappl_system_t *system = data;
  const char *status = NULL;
  fprintf(stderr, "[setup] callback entered\\n");
  if (!papplClientHTMLAuthorize(client))
    return false;

  fprintf(stderr, "[setup] authorized method=%d\\n", (int)papplClientGetMethod(client));
  if (papplClientGetMethod(client) == HTTP_STATE_POST) {
    cups_option_t *form = NULL;
    int num_form = papplClientGetForm(client, &form);
    char printer_name[128] = "";
    char device_uri[1024] = "";
    char device_id[1024] = "";
    const char *value;

    if (num_form <= 0 || !papplClientIsValidForm(client, num_form, form)) {
      status = "Invalid form submission.";
    } else {
      value = cupsGetOption("printer_name", num_form, form);
      if (value) snprintf(printer_name, sizeof(printer_name), "%s", value);
      value = cupsGetOption("device_uri", num_form, form);
      if (value) snprintf(device_uri, sizeof(device_uri), "%s", value);

      if (!printer_name[0]) {
        status = "Please enter a printer name.";
      } else if (!strcmp(device_uri, "socket")) {
        char hostname[256] = "";
        http_addrlist_t *addresses;
        value = cupsGetOption("hostname", num_form, form);
        if (value) snprintf(hostname, sizeof(hostname), "%s", value);
        if (!hostname[0] || (addresses = httpAddrGetList(hostname, AF_UNSPEC, "9100")) == NULL) {
          status = "Unable to resolve the network printer hostname or IP address.";
        } else {
          httpAddrFreeList(addresses);
          httpAssembleURI(HTTP_URI_CODING_ALL, device_uri, sizeof(device_uri),
                          "socket", NULL, hostname, 9100, "/");
        }
      } else {
        char *separator = strchr(device_uri, '|');
        if (!separator) {
          status = "Please select a USB printer.";
        } else {
          *separator++ = '\0';
          snprintf(device_id, sizeof(device_id), "%s", separator);
        }
      }

      if (!status && device_uri[0]) {
        pappl_printer_t *printer = papplPrinterCreate(system, 0, printer_name,
                                                       "hp1020",
                                                       device_id[0] ? device_id : NULL,
                                                       device_uri);
        if (printer) {
          cupsFreeOptions(num_form, form);
          papplClientRespondRedirect(client, HTTP_STATUS_FOUND, "/ipp/print");
          return true;
        }
        status = strerror(errno);
      }
    }
    cupsFreeOptions(num_form, form);
  }

  fprintf(stderr, "[setup] rendering header\\n");
  papplClientHTMLHeader(client, "HP LaserJet 1020 - Add Printer", 0);
  papplClientHTMLPuts(client, "<h1>Add Printer</h1>\n");
  if (status) {
    papplClientHTMLPuts(client, "<p class=\"banner\">");
    papplClientHTMLEscape(client, status, strlen(status));
    papplClientHTMLPuts(client, "</p>\n");
  }
  papplClientHTMLStartForm(client, "/addprinter", false);
  papplClientHTMLPuts(client,
    "<p>Printer name: <input name=\"printer_name\" required value=\"HP1020\"></p>\n"
    "<p>Connection: <select name=\"device_uri\" id=\"device_uri\">\n"
    "<option value=\"\">Select USB device</option>\n");
  setup_device_data_t device_data = { client };
  fprintf(stderr, "[setup] enumerating USB\\n");
  papplDeviceList(PAPPL_DEVTYPE_USB, setup_device_cb, &device_data, NULL, NULL);
  fprintf(stderr, "[setup] USB enumeration complete\\n");
  papplClientHTMLPuts(client,
    "<option value=\"socket\">Network Printer (RAW/AppSocket)</option>\n"
    "</select></p>\n"
    "<p>Network IP/hostname: <input name=\"hostname\" placeholder=\"192.168.1.100\"></p>\n"
    "<p><button type=\"submit\">Add Printer</button></p>\n"
    "</form>\n");
  fprintf(stderr, "[setup] before footer\\n");
  papplClientHTMLFooter(client);
  fprintf(stderr, "[setup] after footer\\n");
  fprintf(stderr, "[setup] response complete\\n");
  return true;
}

static void
usage(const char *name)
{
  fprintf(stderr, "Usage: %s --acl /path/to/hp1020.acl [--state DIR] [--ipp-port PORT]\n", name);
}

int
main(int argc, char *argv[])
{
  const char *state_dir = "/Library/Application Support/HP1020Printer";
  int ipp_port = 0;

  for (int i = 1; i < argc; i++) {
    if (!strcmp(argv[i], "--acl") && i + 1 < argc) {
      snprintf(g_acl_path, sizeof(g_acl_path), "%s", argv[++i]);
    } else if (!strcmp(argv[i], "--state") && i + 1 < argc) {
      state_dir = argv[++i];
    } else if (!strcmp(argv[i], "--ipp-port") && i + 1 < argc) {
      ipp_port = atoi(argv[++i]);
    } else {
      usage(argv[0]);
      return 2;
    }
  }

  if (!g_acl_path[0] || access(g_acl_path, R_OK) != 0) {
    usage(argv[0]);
    return 2;
  }

  if (mkdir(state_dir, 0755) != 0 && errno != EEXIST) {
    perror("mkdir state");
    return 1;
  }

  pappl_system_t *system = papplSystemCreate(
      PAPPL_SOPTIONS_WEB_INTERFACE | PAPPL_SOPTIONS_WEB_LOG,
      "HP LaserJet 1020 Printer Application", ipp_port, NULL,
      state_dir, NULL, PAPPL_LOGLEVEL_INFO, NULL, false);
  if (!system) {
    fprintf(stderr, "Unable to create PAPPL system\n");
    return 1;
  }

  // Replace PAPPL's direct socket transport with a lightweight device handle.
  // The Rust backend owns the two-session HP 1020 RAW TCP firmware/job protocol.
  papplDeviceRemoveScheme("socket");
  papplDeviceAddScheme("socket", PAPPL_DEVTYPE_CUSTOM_NETWORK, NULL,
                       network_device_open, network_device_close,
                       network_device_read, network_device_write,
                       network_device_status, network_device_id);

  // PAPPL does not start accepting IPP connections until listeners are added.
  if (!papplSystemAddListeners(system, "127.0.0.1")) {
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

  // Keep PAPPL in single-queue mode so the established /ipp/print resource
  // remains stable. Provide a small setup page without enabling MULTI_QUEUE.
  papplSystemAddResourceCallback(system, "/", "text/html", setup_page, system);
  papplSystemAddResourceCallback(system, "/addprinter", "text/html", setup_page, system);

  // No printer target is baked into the package. The local PAPPL web interface
  // lets the user add a discovered USB device or enter a network printer address.
  papplSystemRun(system);
  papplSystemDelete(system);
  return 0;
}
