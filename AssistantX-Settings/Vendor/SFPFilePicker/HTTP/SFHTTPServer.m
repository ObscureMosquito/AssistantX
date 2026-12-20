#import "SFHTTPServer.h"

#include <sys/socket.h>
#include <sys/select.h>
#include <sys/stat.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <ifaddrs.h>
#include <pthread.h>
#include <string.h>
#include <stdlib.h>
#include <stdio.h>
#include <unistd.h>
#include <errno.h>
#include <time.h>
#include <fcntl.h>
#include <limits.h>
#include <stdarg.h>

#define SFHTTP_HDR_MAX 8192
#define SFHTTP_BODY_MAX (256LL * 1024 * 1024)
#define SFHTTP_CHUNK (64 * 1024)
#define SFHTTP_RECV_TIMEOUT 15
#define SFHTTP_MAX_CONNS 4
#define SFHTTP_FNAME_MAX 256
#define SFHTTP_POLL_USEC 500000

static const char *SFHTTP_HTML =
    "<!DOCTYPE html>"
    "<html><head><meta charset='utf-8'>"
    "<title>Skyglow File Upload</title>"
    "<style>"
    "body{margin:20px;background:#eee;color:#111;font-family:Helvetica,Arial,sans-serif;font-size:16px}"
    ".box{margin:0 auto;padding:12px;max-width:420px;background:#fff;border:1px solid #999}"
    "h1{margin:0 0 12px;font-size:20px}"
    ".dir{margin:0 0 12px;font-size:12px;color:#555;word-wrap:break-word}"
    "input{margin:0 0 12px}"
    "</style></head><body>"
    "<div class='box'>"
    "<h1>Skyglow Upload</h1>"
    "<p class='dir'>%s</p>"
    "<form action='/upload' method='POST' enctype='multipart/form-data'>"
    "<p><input type='file' name='file'></p>"
    "<p><input type='submit' value='Upload'></p>"
    "</form></div></body></html>";

typedef struct {
    int fd;
    id server;
} sfhttp_conn_t;

static void sfhttp_progress(id server, float progress);
static int sfhttp_write_all(int fd, const char *buf, size_t len);

static const void *sfhttp_memmem(const void *hay, size_t hLen,
                                 const void *ndl, size_t nLen) {
    if (nLen == 0) return hay;
    if (hLen < nLen) return NULL;

    const unsigned char *h = (const unsigned char *)hay;
    const unsigned char *n = (const unsigned char *)ndl;
    size_t limit = hLen - nLen;

    for (size_t i = 0; i <= limit; i++) {
        if (h[i] == n[0] && memcmp(h + i, n, nLen) == 0)
            return h + i;
    }
    return NULL;
}

static ssize_t sfhttp_read_headers(int fd, char *buf, size_t bufmax,
                                   size_t *hdrEnd) {
    size_t total = 0;
    static const char sep[] = "\r\n\r\n";

    while (total < bufmax) {
        ssize_t n = recv(fd, buf + total, bufmax - total, 0);
        if (n <= 0) return -1;

        total += (size_t)n;

        const char *found = (const char *)sfhttp_memmem(buf, total, sep, 4);
        if (found) {
            *hdrEnd = (size_t)(found - buf) + 4;
            return (ssize_t)total;
        }
    }

    return -1;
}

static int sfhttp_write_all(int fd, const char *buf, size_t len) {
    size_t total = 0;

    while (total < len) {
        ssize_t n = write(fd, buf + total, len - total);
        if (n <= 0) return 0;
        total += (size_t)n;
    }

    return 1;
}

static int sfhttp_get_header(const char *block, const char *name,
                             char *out, size_t outLen) {
    size_t nLen = strlen(name);
    const char *p = block;

    while (*p) {
        const char *eol = strstr(p, "\r\n");
        if (!eol) eol = p + strlen(p);

        if ((size_t)(eol - p) > nLen + 1) {
            if (strncasecmp(p, name, nLen) == 0 && p[nLen] == ':') {
                const char *v = p + nLen + 1;
                while (*v == ' ') v++;

                size_t vLen = (size_t)(eol - v);
                if (vLen >= outLen) vLen = outLen - 1;

                memcpy(out, v, vLen);
                out[vLen] = '\0';
                return 1;
            }
        }

        if (*eol == '\0') break;
        p = eol + 2;
    }

    return 0;
}

static int sfhttp_get_param(const char *val, const char *param,
                            char *out, size_t outLen) {
    size_t pLen = strlen(param);
    const char *p = val;

    while (*p) {
        while (*p == ' ' || *p == ';') p++;

        if (strncasecmp(p, param, pLen) == 0 && p[pLen] == '=') {
            const char *v = p + pLen + 1;

            if (*v == '"') {
                v++;
                const char *end = strchr(v, '"');
                if (!end) return 0;

                size_t len = (size_t)(end - v);
                if (len >= outLen) len = outLen - 1;
                memcpy(out, v, len);
                out[len] = '\0';
            } else {
                size_t len = 0;
                while (v[len] && v[len] != ';' && v[len] != ' ') len++;

                if (len >= outLen) len = outLen - 1;
                memcpy(out, v, len);
                out[len] = '\0';
            }

            return 1;
        }

        while (*p && *p != ';') p++;
    }

    return 0;
}

static void sfhttp_url_decode(const char *in, char *out, size_t outLen) {
    size_t j = 0;

    for (size_t i = 0; in[i] && j + 1 < outLen; i++) {
        if (in[i] == '%' && in[i + 1] && in[i + 2]) {
            char hex[3] = { in[i + 1], in[i + 2], '\0' };
            char *endp = NULL;
            long v = strtol(hex, &endp, 16);

            if (endp == hex + 2) {
                out[j++] = (char)v;
                i += 2;
                continue;
            }
        }

        out[j++] = in[i];
    }

    out[j] = '\0';
}

static int sfhttp_sanitize_fname(const char *raw, char *out, size_t outLen) {
    char decoded[SFHTTP_FNAME_MAX];
    sfhttp_url_decode(raw, decoded, sizeof(decoded));

    const char *last = strrchr(decoded, '/');
    const char *base = last ? last + 1 : decoded;

    if (base[0] == '\0' || strcmp(base, ".") == 0 || strcmp(base, "..") == 0)
        return 0;

    for (const char *c = base; *c; c++) {
        unsigned char u = (unsigned char)*c;
        if (u < 0x20 || u == 0x7F) return 0;
    }

    size_t len = strlen(base);
    if (len >= outLen) return 0;
    memcpy(out, base, len + 1);
    return 1;
}

static void sfhttp_html_escape(const char *in, char *out, size_t outLen) {
    size_t j = 0;

    for (; *in; in++) {
        const char *rep = NULL;
        switch (*in) {
            case '&': rep = "&amp;"; break;
            case '<': rep = "&lt;"; break;
            case '>': rep = "&gt;"; break;
            case '"': rep = "&quot;"; break;
            case '\'': rep = "&#39;"; break;
        }

        size_t n = rep ? strlen(rep) : 1;
        if (j + n >= outLen) break;
        if (rep) memcpy(out + j, rep, n);
        else out[j] = *in;
        j += n;
    }

    out[j] = '\0';
}

static void sfhttp_send_header(int fd, int code, const char *status,
                               const char *ctype, size_t bodyLen) {
    char buf[256];
    int n = snprintf(buf, sizeof(buf),
                     "HTTP/1.0 %d %s\r\n"
                     "Content-Type: %s\r\n"
                     "Content-Length: %zu\r\n"
                     "Connection: close\r\n"
                     "\r\n",
                     code, status, ctype, bodyLen);
    if (n > 0) sfhttp_write_all(fd, buf, (size_t)n);
}

static void sfhttp_send(int fd, int code, const char *status, const char *ctype, const char *body) {
    size_t len = strlen(body);
    sfhttp_send_header(fd, code, status, ctype, len);
    sfhttp_write_all(fd, body, len);
}

@interface SFHTTPServer () {
@public
    uint16_t _boundPort;
    volatile BOOL _running;
    pthread_mutex_t _mutex;
    int _activeConns;
    id<SFHTTPServerDelegate> _delegate;
    NSString *_directory;
}
@end

@interface SFHTTPServer (Private)
- (void)_deliverLog:(NSString *)msg;
- (void)_deliverProgress:(NSNumber *)progress;
@end

static NSString *sfhttp_string_from_cstr(const char *cstr) {
    if (!cstr) return @"";

    NSString *s = [NSString stringWithCString:cstr encoding:NSUTF8StringEncoding];
    if (!s) s = [NSString stringWithCString:cstr encoding:NSISOLatin1StringEncoding];
    return s ?: @"";
}

static void sfhttp_log(id server, const char *fmt, ...) {
    char buf[512];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(buf, sizeof(buf), fmt, ap);
    va_end(ap);

    time_t t = time(NULL);
    struct tm tm;
    char ts[32];
    localtime_r(&t, &tm);
    strftime(ts, sizeof(ts), "%H:%M:%S", &tm);

    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    NSString *line = [NSString stringWithFormat:@"[%s] %@", ts, sfhttp_string_from_cstr(buf)];
    [(SFHTTPServer *)server performSelectorOnMainThread:@selector(_deliverLog:)
                                            withObject:line
                                         waitUntilDone:NO];
    [pool release];
}

static void sfhttp_progress(id server, float progress) {
    if (progress < 0.0f) progress = 0.0f;
    if (progress > 1.0f) progress = 1.0f;

    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [(SFHTTPServer *)server performSelectorOnMainThread:@selector(_deliverProgress:)
                                             withObject:[NSNumber numberWithFloat:progress]
                                          waitUntilDone:NO];
    [pool release];
}

static int sfhttp_recv_more(int fd, char *buf, size_t *have, size_t cap,
                            unsigned long long *consumed, unsigned long long total) {
    size_t room = cap - *have;
    if ((unsigned long long)room > total - *consumed) room = (size_t)(total - *consumed);
    if (room == 0) return 0;

    ssize_t n = recv(fd, buf + *have, room, 0);
    if (n <= 0) return 0;

    *have += (size_t)n;
    *consumed += (unsigned long long)n;
    return 1;
}

static void sfhttp_handle_upload(int fd,
                                 const char *hdrs,
                                 const char *bodyPrefixBuf,
                                 size_t bodyPrefixLen,
                                 const char *destDir,
                                 id server) {
    int code = 400;
    const char *status = "Bad Request";
    const char *msg = NULL;
    int err = 0;

    char *buf = NULL;
    int outFd = -1;
    char clStr[32] = {0};
    char ctVal[256] = {0};
    char boundary[128] = {0};
    char delim[132];
    char cdVal[256] = {0};
    char rawName[SFHTTP_FNAME_MAX] = {0};
    char safeName[SFHTTP_FNAME_MAX] = {0};
    char resolvedDir[PATH_MAX];
    char destPath[PATH_MAX];
    char tempPath[PATH_MAX] = {0};
    char *endp = NULL;
    char *part, *partHdrEnd, *dataStart;
    const char *fileEnd;
    long long bodyLen64;
    unsigned long long bodyLen, consumed, written = 0;
    size_t have, delimLen;

    if (!sfhttp_get_header(hdrs, "Content-Length", clStr, sizeof(clStr))) {
        msg = "Missing Content-Length";
        goto fail;
    }

    errno = 0;
    bodyLen64 = strtoll(clStr, &endp, 10);
    if (errno != 0 || endp == clStr || bodyLen64 <= 0) {
        msg = "Invalid Content-Length";
        goto fail;
    }
    if (bodyLen64 > SFHTTP_BODY_MAX) {
        code = 413;
        status = "Request Entity Too Large";
        msg = "File too large (max 256 MB)";
        goto fail;
    }
    bodyLen = (unsigned long long)bodyLen64;

    if (!sfhttp_get_header(hdrs, "Content-Type", ctVal, sizeof(ctVal)) ||
        strncasecmp(ctVal, "multipart/form-data", 19) != 0) {
        msg = "Expected multipart/form-data";
        goto fail;
    }
    if (!sfhttp_get_param(ctVal, "boundary", boundary, sizeof(boundary))) {
        msg = "Missing boundary";
        goto fail;
    }

    buf = (char *)malloc(SFHTTP_CHUNK + 1);
    if (!buf) {
        code = 500;
        status = "Internal Server Error";
        msg = "Out of memory";
        goto fail;
    }

    have = (bodyPrefixLen < bodyLen) ? bodyPrefixLen : (size_t)bodyLen;
    memcpy(buf, bodyPrefixBuf, have);
    consumed = have;

    snprintf(delim, sizeof(delim), "--%s\r\n", boundary);
    delimLen = strlen(delim);
    for (;;) {
        part = (char *)sfhttp_memmem(buf, have, delim, delimLen);
        partHdrEnd = part ? (char *)sfhttp_memmem(part + delimLen, have - (size_t)(part + delimLen - buf), "\r\n\r\n", 4) : NULL;
        if (partHdrEnd) break;

        if (!sfhttp_recv_more(fd, buf, &have, SFHTTP_CHUNK, &consumed, bodyLen)) {
            msg = (consumed < bodyLen && have < SFHTTP_CHUNK) ? "Incomplete body" : "Part headers not found";
            goto fail;
        }
    }

    dataStart = partHdrEnd + 4;
    *partHdrEnd = '\0';

    if (!sfhttp_get_header(part + delimLen, "Content-Disposition", cdVal, sizeof(cdVal)) ||
        !sfhttp_get_param(cdVal, "filename", rawName, sizeof(rawName))) {
        msg = "No filename in part";
        goto fail;
    }
    if (!sfhttp_sanitize_fname(rawName, safeName, sizeof(safeName))) {
        msg = "Invalid filename";
        goto fail;
    }

    if (!realpath(destDir, resolvedDir)) {
        err = errno;
        code = 500;
        status = "Internal Server Error";
        msg = "Cannot resolve destination";
        goto fail;
    }

    snprintf(destPath, sizeof(destPath), "%s/%s", resolvedDir, safeName);
    if ((size_t)snprintf(tempPath, sizeof(tempPath), "%s/.%s.sfpupload", resolvedDir, safeName) >= sizeof(tempPath)) {
        tempPath[0] = '\0';
        msg = "Filename too long";
        goto fail;
    }

    outFd = open(tempPath, O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW, 0644);
    if (outFd < 0) {
        err = errno;
        tempPath[0] = '\0';
        code = 500;
        status = "Internal Server Error";
        msg = "Cannot create file";
        goto fail;
    }

    have -= (size_t)(dataStart - buf);
    memmove(buf, dataStart, have);

    snprintf(delim, sizeof(delim), "\r\n--%s", boundary);
    delimLen = strlen(delim);
    for (;;) {
        fileEnd = (const char *)sfhttp_memmem(buf, have, delim, delimLen);
        size_t flush = fileEnd ? (size_t)(fileEnd - buf)
                     : (consumed == bodyLen) ? have
                     : (have > delimLen - 1 ? have - (delimLen - 1) : 0);

        if (flush) {
            if (!sfhttp_write_all(outFd, buf, flush)) {
                err = errno;
                code = 500;
                status = "Internal Server Error";
                msg = "Write failed";
                goto fail;
            }
            written += flush;
        }
        if (fileEnd || consumed == bodyLen) break;

        have -= flush;
        memmove(buf, buf + flush, have);

        if (!sfhttp_recv_more(fd, buf, &have, SFHTTP_CHUNK, &consumed, bodyLen)) {
            msg = "Incomplete body";
            goto fail;
        }
        sfhttp_progress(server, (float)((double)consumed / (double)bodyLen));
    }

    while (consumed < bodyLen) {
        have = 0;
        if (!sfhttp_recv_more(fd, buf, &have, SFHTTP_CHUNK, &consumed, bodyLen)) break;
    }

    if (close(outFd) != 0) {
        outFd = -1;
        err = errno;
        code = 500;
        status = "Internal Server Error";
        msg = "Write failed";
        goto fail;
    }
    outFd = -1;

    if (rename(tempPath, destPath) != 0) {
        err = errno;
        code = 500;
        status = "Internal Server Error";
        msg = "Cannot create file";
        goto fail;
    }

    free(buf);
    sfhttp_progress(server, 1.0f);
    sfhttp_log(server, "Uploaded '%s' (%llu bytes)", safeName, written);
    sfhttp_send(fd, 200, "OK", "text/html; charset=utf-8",
                "<!DOCTYPE html><html><head><meta charset='utf-8'>"
                "<meta http-equiv='refresh' content='2;url=/'>"
                "<title>Upload Complete</title>"
                "<style>body{margin:20px;background:#eee;color:#111;"
                "font-family:Helvetica,Arial,sans-serif;font-size:16px}"
                ".box{margin:0 auto;padding:12px;max-width:420px;background:#fff;"
                "border:1px solid #999}</style></head><body>"
                "<div class='box'><h1>Upload complete</h1>"
                "<p>Returning to the upload form...</p></div></body></html>");
    return;

fail:
    if (outFd >= 0) close(outFd);
    if (tempPath[0]) unlink(tempPath);
    free(buf);
    sfhttp_send(fd, code, status, "text/plain", msg);
    if (err)
        sfhttp_log(server, "Upload failed: %s '%s': %s", msg, safeName, strerror(err));
    else if (safeName[0] || rawName[0])
        sfhttp_log(server, "Upload failed: %s '%s'", msg, safeName[0] ? safeName : rawName);
    else
        sfhttp_log(server, "Upload failed: %s", msg);
    sfhttp_progress(server, 0.0f);
}

static void sfhttp_serve(int fd, SFHTTPServer *server) {
    char hdrBuf[SFHTTP_HDR_MAX];
    size_t bodyStart = 0;
    ssize_t total = sfhttp_read_headers(fd, hdrBuf, sizeof(hdrBuf) - 1, &bodyStart);
    if (total < 0) return;

    hdrBuf[total] = '\0';

    char method[8] = {0};
    char path[256] = {0};
    sscanf(hdrBuf, "%7s %255s", method, path);

    if (strcmp(method, "GET") == 0 && strcmp(path, "/") == 0) {
        char dir[1024];
        char html[4096];
        sfhttp_html_escape(server->_directory ? [server->_directory UTF8String] : "/", dir, sizeof(dir));
        snprintf(html, sizeof(html), SFHTTP_HTML, dir);
        sfhttp_send(fd, 200, "OK", "text/html; charset=utf-8", html);
        sfhttp_progress(server, 0.0f);
        sfhttp_log(server, "GET / \xE2\x80\x94 served upload form");
    } else if (strcmp(method, "POST") == 0 && strcmp(path, "/upload") == 0) {
        char headers[SFHTTP_HDR_MAX];
        memcpy(headers, hdrBuf, bodyStart);
        headers[bodyStart] = '\0';

        sfhttp_handle_upload(fd, headers, hdrBuf + bodyStart, (size_t)total - bodyStart,
                             [server->_directory fileSystemRepresentation], server);
    } else {
        sfhttp_send(fd, 404, "Not Found", "text/plain", "Not found");
        sfhttp_progress(server, 0.0f);
        sfhttp_log(server, "%s %s \xE2\x80\x94 404", method, path);
    }
}

static void *sfhttp_connection_thread(void *arg) {
    sfhttp_conn_t *ctx = (sfhttp_conn_t *)arg;
    int fd = ctx->fd;
    SFHTTPServer *server = (SFHTTPServer *)ctx->server;
    free(ctx);

    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    sfhttp_serve(fd, server);
    [pool release];
    close(fd);

    pthread_mutex_lock(&server->_mutex);
    server->_activeConns--;
    pthread_mutex_unlock(&server->_mutex);

    [server release];
    return NULL;
}

typedef struct {
    int listenFd;
    id server;
} sfhttp_accept_t;

// Closing the socket doesn't wake accept() on Darwin, so this polls _running and owns the socket.
static void *sfhttp_accept_loop(void *arg) {
    sfhttp_accept_t *ctx = (sfhttp_accept_t *)arg;
    int listenFd = ctx->listenFd;
    SFHTTPServer *server = (SFHTTPServer *)ctx->server;
    free(ctx);

    while (server->_running) {
        fd_set fds;
        FD_ZERO(&fds);
        FD_SET(listenFd, &fds);
        struct timeval timeout = { 0, SFHTTP_POLL_USEC };

        if (select(listenFd + 1, &fds, NULL, NULL, &timeout) <= 0) continue;
        if (!server->_running) break;

        int clientFd = accept(listenFd, NULL, NULL);
        if (clientFd < 0) continue;

#ifdef SO_NOSIGPIPE
        int one = 1;
        setsockopt(clientFd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));
#endif

        struct timeval tv = { SFHTTP_RECV_TIMEOUT, 0 };
        setsockopt(clientFd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
        setsockopt(clientFd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));

        pthread_mutex_lock(&server->_mutex);
        BOOL full = (server->_activeConns >= SFHTTP_MAX_CONNS);
        if (!full) server->_activeConns++;
        pthread_mutex_unlock(&server->_mutex);

        if (full) {
            sfhttp_send(clientFd, 503, "Service Unavailable", "text/plain", "Too many connections");
            close(clientFd);
            sfhttp_log(server, "Connection rejected (limit %d reached)", SFHTTP_MAX_CONNS);
            continue;
        }

        sfhttp_conn_t *conn = (sfhttp_conn_t *)malloc(sizeof(sfhttp_conn_t));
        pthread_t thr;
        if (conn) {
            conn->fd = clientFd;
            conn->server = [server retain];
        }
        if (!conn || pthread_create(&thr, NULL, sfhttp_connection_thread, conn) != 0) {
            if (conn) {
                [server release];
                free(conn);
            }
            pthread_mutex_lock(&server->_mutex);
            server->_activeConns--;
            pthread_mutex_unlock(&server->_mutex);
            close(clientFd);
            continue;
        }
        pthread_detach(thr);
    }

    close(listenFd);
    [server release];
    return NULL;
}

@implementation SFHTTPServer

- (instancetype)init {
    self = [super init];
    if (self) {
        pthread_mutex_init(&_mutex, NULL);
    }
    return self;
}

- (void)dealloc {
    [self stop];
    [_directory release];
    pthread_mutex_destroy(&_mutex);
    [super dealloc];
}

- (uint16_t)boundPort {
    return _boundPort;
}

- (BOOL)startInDirectory:(NSString *)dir
               startPort:(uint16_t)port
                delegate:(id<SFHTTPServerDelegate>)del {
    if (_running) return NO;

    int fd = -1;
    uint16_t boundPort = 0;

    for (int i = 0; i < 10; i++) {
        fd = socket(AF_INET, SOCK_STREAM, 0);
        if (fd < 0) continue;

        int yes = 1;
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, sizeof(yes));

        struct sockaddr_in addr;
        memset(&addr, 0, sizeof(addr));
        addr.sin_family = AF_INET;
        addr.sin_addr.s_addr = INADDR_ANY;
        addr.sin_port = htons(port + (uint16_t)i);

        if (bind(fd, (struct sockaddr *)&addr, sizeof(addr)) == 0) {
            boundPort = port + (uint16_t)i;
            break;
        }

        close(fd);
        fd = -1;
    }

    if (fd < 0) return NO;
    if (listen(fd, 5) != 0) {
        close(fd);
        return NO;
    }

    sfhttp_accept_t *ctx = (sfhttp_accept_t *)malloc(sizeof(sfhttp_accept_t));
    if (!ctx) {
        close(fd);
        return NO;
    }
    ctx->listenFd = fd;
    ctx->server = [self retain];

    _delegate = del;
    [_directory release];
    _directory = [dir copy];
    _boundPort = boundPort;
    _running = YES;

    pthread_t thr;
    if (pthread_create(&thr, NULL, sfhttp_accept_loop, ctx) != 0) {
        _running = NO;
        _boundPort = 0;
        _delegate = nil;
        free(ctx);
        close(fd);
        [self release];
        return NO;
    }
    pthread_detach(thr);

    return YES;
}

- (void)stop {
    _running = NO;
    _boundPort = 0;
    _delegate = nil;
}

- (void)_deliverLog:(NSString *)msg {
    if ([_delegate respondsToSelector:@selector(httpServer:didLog:)]) {
        [_delegate httpServer:self didLog:msg];
    }
}

- (void)_deliverProgress:(NSNumber *)progress {
    if ([_delegate respondsToSelector:@selector(httpServer:didUpdateUploadProgress:)]) {
        [_delegate httpServer:self didUpdateUploadProgress:[progress floatValue]];
    }
}

+ (NSString *)localIPAddress {
    struct ifaddrs *ifas = NULL;
    if (getifaddrs(&ifas) != 0) return nil;

    NSString *result = nil;

    for (struct ifaddrs *ifa = ifas; ifa; ifa = ifa->ifa_next) {
        if (!ifa->ifa_addr) continue;
        if (ifa->ifa_addr->sa_family != AF_INET) continue;
        if (strcmp(ifa->ifa_name, "lo0") == 0) continue;

        struct sockaddr_in *sin = (struct sockaddr_in *)ifa->ifa_addr;
        char ipStr[INET_ADDRSTRLEN];

        if (inet_ntop(AF_INET, &sin->sin_addr, ipStr, sizeof(ipStr))) {
            result = [NSString stringWithUTF8String:ipStr];
            break;
        }
    }

    freeifaddrs(ifas);
    return result;
}

@end
