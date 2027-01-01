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
#include <sys/un.h>
#include <pthread.h>
#include <stdatomic.h>
#include <time.h>

#include "hp1020_ffi.h"

#include <errno.h>
#include <stdint.h>
#include <stddef.h>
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
static char g_network_config_path[1024];
static char g_control_socket_path[sizeof(((struct sockaddr_un *)0)->sun_path)];
static atomic_bool g_control_server_ready = ATOMIC_VAR_INIT(false);
static bool read_network_config(const char *path, char *host, size_t host_size, uint16_t *port);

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
  } else if (!strncmp(device_uri, "hp1020://", 9)) {
    char host[256];
    uint16_t port = 9100;
    if (!g_network_config_path[0] ||
        !read_network_config(g_network_config_path, host, sizeof(host), &port)) {
      status = -31;
      papplLogJob(job, PAPPL_LOGLEVEL_ERROR, "HP 1020 network target is not configured or is invalid");
    } else {
      status = hp1020_send_job(host, port, g_acl_path, bytes, length);
    }
  } else if (!strncmp(device_uri, "socket://", 9)) {
    char host[256];
    uint16_t port = 9100;
    if (!parse_socket_uri(device_uri, host, sizeof(host), &port)) {
      status = -32;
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


static bool
read_network_config(const char *path, char *host, size_t host_size, uint16_t *port)
{
  FILE *fp = fopen(path, "r");
  char line[512];
  char *separator, *tail;
  unsigned long parsed_port = 9100;
  http_addrlist_t *addresses;

  if (!fp) return false;
  if (!fgets(line, sizeof(line), fp)) {
    fclose(fp);
    return false;
  }
  fclose(fp);

  line[strcspn(line, "\r\n")] = '\0';
  separator = strrchr(line, ':');
  if (separator) {
    *separator++ = '\0';
    parsed_port = strtoul(separator, &tail, 10);
    if (tail == separator || *tail || parsed_port == 0 || parsed_port > 65535)
      return false;
  }
  if (!line[0] || strlen(line) >= host_size)
    return false;

  addresses = httpAddrGetList(line, AF_UNSPEC, NULL);
  if (!addresses)
    return false;
  httpAddrFreeList(addresses);

  snprintf(host, host_size, "%s", line);
  *port = (uint16_t)parsed_port;
  return true;
}

static void *control_server_thread(void *unused) {
  (void)unused;
  int server_fd = socket(AF_UNIX, SOCK_STREAM, 0);
  if (server_fd < 0) { fprintf(stderr, "HP1020: control socket create failed: %s\n", strerror(errno)); return NULL; }
  struct sockaddr_un address; memset(&address, 0, sizeof(address)); address.sun_family = AF_UNIX;
  snprintf(address.sun_path, sizeof(address.sun_path), "%s", g_control_socket_path); unlink(address.sun_path);
  socklen_t address_length = (socklen_t)(offsetof(struct sockaddr_un, sun_path) + strlen(address.sun_path) + 1);
  if (bind(server_fd, (struct sockaddr *)&address, address_length) != 0 || chmod(address.sun_path, 0600) != 0 || listen(server_fd, 4) != 0) {
    fprintf(stderr, "HP1020: control socket bind failed: %s\n", strerror(errno)); close(server_fd); unlink(address.sun_path); return NULL;
  }
  atomic_store_explicit(&g_control_server_ready, true, memory_order_release);
  fprintf(stderr, "HP1020: local reinitialize control socket ready\n");
  for (;;) {
    int client_fd = accept(server_fd, NULL, NULL); if (client_fd < 0) { if (errno == EINTR) continue; continue; }
    uid_t peer_uid = (uid_t)-1; gid_t peer_gid = (gid_t)-1; char command[64] = {0};
    ssize_t count = read(client_fd, command, sizeof(command) - 1);
    if (getpeereid(client_fd, &peer_uid, &peer_gid) != 0 || (peer_uid != 0 && peer_uid != geteuid())) {
      dprintf(client_fd, "ERROR: administrator authorization required\n");
    } else if (count > 0 && !strncmp(command, "INITIALIZE", 10)) {
      char host[256]; uint16_t port = 9100;
      if (!read_network_config(g_network_config_path, host, sizeof(host), &port)) dprintf(client_fd, "ERROR: printer target is not configured\n");
      else {
        int status = hp1020_initialize_printer(host, port, g_acl_path);
        if (status == 0) { fprintf(stderr, "HP1020: firmware manually reinitialized for %s:%u\n", host, port); dprintf(client_fd, "OK: printer firmware initialized\n"); }
        else { fprintf(stderr, "HP1020: manual firmware initialization failed (%d)\n", status); dprintf(client_fd, "ERROR: firmware initialization failed (%d)\n", status); }
      }
    } else dprintf(client_fd, "ERROR: unsupported control command\n");
    close(client_fd);
  }
  return NULL;
}
static bool start_control_server(const char *state_dir) {
  pthread_t thread;
  int n = snprintf(g_control_socket_path, sizeof(g_control_socket_path), "%s/control.sock", state_dir);
  if (n < 0 || (size_t)n >= sizeof(g_control_socket_path)) return false;
  atomic_store_explicit(&g_control_server_ready, false, memory_order_relaxed);
  if (pthread_create(&thread, NULL, control_server_thread, NULL) != 0) return false;
  pthread_detach(thread);
  // Do not advertise startup as complete until bind/listen has succeeded.
  const struct timespec pause = { 0, 100000000 };
  for (unsigned i = 0; i < 50; i++) {
    if (atomic_load_explicit(&g_control_server_ready, memory_order_acquire)) return true;
    nanosleep(&pause, NULL);
  }
  return false;
}
static bool
add_usb_device(const char *device_info, const char *device_uri,
               const char *device_id, void *data)
{
  pappl_system_t *system = data;
  pappl_printer_t *printer;

  if (!device_uri || strncmp(device_uri, "usb://", 6) != 0)
    return false;
  if ((!device_info || !strstr(device_info, "1020")) &&
      (!device_id || !strstr(device_id, "1020")))
    return false;
  if (papplSystemFindPrinter(system, NULL, 0, device_uri))
    return false;

  printer = papplPrinterCreate(system, 0, "HP LaserJet 1020", "hp1020",
                               device_id, device_uri);
  if (printer) {
    fprintf(stderr, "HP1020: discovered and added USB printer: %s\n", device_info ? device_info : device_uri);
    return true;
  }
  fprintf(stderr, "HP1020: could not add USB printer %s: %s\n", device_uri, strerror(errno));
  return false;
}

static void
usage(const char *name)
{
  fprintf(stderr, "Usage: %s --acl /path/to/hp1020.acl [--state DIR] [--ipp-port PORT] [--network-config FILE]\n", name);
}

int
main(int argc, char *argv[])
{
  const char *state_dir = "/Library/Application Support/HP1020Printer";
  const char *network_config = NULL;
  int ipp_port = 0;
  char network_host[256] = "";
  uint16_t network_port = 9100;

  for (int i = 1; i < argc; i++) {
    if (!strcmp(argv[i], "--acl") && i + 1 < argc) {
      snprintf(g_acl_path, sizeof(g_acl_path), "%s", argv[++i]);
    } else if (!strcmp(argv[i], "--state") && i + 1 < argc) {
      state_dir = argv[++i];
    } else if (!strcmp(argv[i], "--ipp-port") && i + 1 < argc) {
      ipp_port = atoi(argv[++i]);
    } else if (!strcmp(argv[i], "--network-config") && i + 1 < argc) {
      network_config = argv[++i];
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
  if (!network_config) {
    snprintf(g_network_config_path, sizeof(g_network_config_path),
             "%s/network-host.conf", state_dir);
  } else {
    snprintf(g_network_config_path, sizeof(g_network_config_path), "%s", network_config);
  }
  network_config = g_network_config_path;

  pappl_system_t *system = papplSystemCreate(
      PAPPL_SOPTIONS_NONE,
      "HP LaserJet 1020 Printer Application", ipp_port, "_print,_universal",
      state_dir, "-", PAPPL_LOGLEVEL_INFO, NULL, false);
  if (!system) {
    fprintf(stderr, "Unable to create PAPPL system\n");
    return 1;
  }

  // HP 1020 RAW transport needs two TCP sessions (ACL firmware, then ZjStream).
  // Keep transport in this process so firmware and print sessions share one engine.
  papplDeviceAddScheme("hp1020", PAPPL_DEVTYPE_CUSTOM_NETWORK, NULL,
                       network_device_open, network_device_close,
                       network_device_read, network_device_write,
                       network_device_status, network_device_id);

  if (!papplSystemAddListeners(system, "127.0.0.1")) {
    fprintf(stderr, "Unable to add local-only PAPPL IPP listener\n");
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

  // Prefer the configured CM428 RAW TCP target. If no network target is
  // configured, discover a directly attached HP LaserJet 1020 USB printer.
  if (read_network_config(network_config, network_host, sizeof(network_host), &network_port)) {
    // The URI remains stable when the physical printer IP changes. Resolve
    // the current host and port from the protected config for every print job.
    const char *device_uri = "hp1020://primary";
    if (!papplSystemFindPrinter(system, NULL, 0, NULL) &&
        !papplPrinterCreate(system, 0, "HP LaserJet 1020 Plus", "hp1020",
                            "MFG:HP;MDL:LaserJet 1020 Plus;CMD:PJL,ACL;CLS:PRINTER;",
                            device_uri)) {
      fprintf(stderr, "HP1020: unable to create network printer queue: %s\n", strerror(errno));
    } else {
      fprintf(stderr, "HP1020: network target configured at %s:%u\n", network_host, network_port);
    }
  } else {
    fprintf(stderr, "HP1020: no network target configured; no network queue will be created.\n");
    papplDeviceList(PAPPL_DEVTYPE_USB, add_usb_device, system, NULL, NULL);
  }

  if (!papplSystemFindPrinter(system, NULL, 0, NULL)) {
    fprintf(stderr, "HP1020: no printer configured. Open HP1020 Printer Utility to add the network printer.\n");
  }

  // A root-owned local socket allows the Utility to force firmware reload.
  // The Rust mutex serializes reinitialization with complete print streams.
  if (!start_control_server(state_dir)) fprintf(stderr, "HP1020: manual reinitialize control unavailable\n");

  // No web interface or setup page is enabled. macOS connects to the local
  // IPP Everywhere endpoint through System Settings -> Printers & Scanners.
  papplSystemRun(system);
  papplSystemDelete(system);
  return 0;
}
