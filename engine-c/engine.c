/*
 * tesladrug-engine.c —— 越狱手机上以 root 跑的配置拦截引擎
 *
 * 纯 POSIX（socket / bind / recvfrom / accept / read / write），不依赖 Foundation、
 * 不依赖 Swift 运行时，所以能在 Linux 上用 clang 交叉编译成 arm64 iOS 二进制。
 *
 * 做两件事：
 *   UDP 53   DNS 劫持：*.teslamotors.com → ANSWER_IP
 *   TCP 4567 配置应答：/feature_configuration → 200 + 篡改后的 JSON + X-Checksum
 *
 * 用法（root）：
 *   tesladrug-engine [--answer 172.20.10.1] [--http 4567] [--dns 53] [--observe]
 */

#include <arpa/inet.h>
#include <errno.h>
#include <netinet/in.h>
#include <pthread.h>
#include <signal.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/socket.h>
#include <sys/types.h>
#include <time.h>
#include <unistd.h>

/* ───────────────────────── 配置 ───────────────────────── */

static char g_answer[64] = "172.20.10.1";
static int g_http_port = 4567;
static int g_dns_port = 53;
static int g_reply = 1;      /* 1 = 回包, 0 = 只观察 */

/* 9 字段，和原版 fsd_mock.py 的 DEFAULT_PAYLOAD 一致 */
static const char *g_payload =
    "{\"eu_fsd_allowed_country_codes\":\"CHN\","
    "\"eu_fsd_allow_region_override\":true,"
    "\"enable_eu_fsd_behavior\":true,"
    "\"full_self_driving\":true,"
    "\"fsd_navigation_supported\":true,"
    "\"fsd_stops_maps\":true,"
    "\"drive_on_nav_maps\":true,"
    "\"lane_support_system\":true,"
    "\"lab_diagnostic_marker\":\"cn-region-http-probe\"}";

static char g_md5[33];

static void logmsg(const char *fmt, ...) {
    char ts[16];
    time_t now = time(NULL);
    struct tm tmv;
    localtime_r(&now, &tmv);
    strftime(ts, sizeof(ts), "%H:%M:%S", &tmv);
    printf("[%s] ", ts);
    va_list ap;
    va_start(ap, fmt);
    vprintf(fmt, ap);
    va_end(ap);
    printf("\n");
    fflush(stdout);
}

#define LOG(...) logmsg(__VA_ARGS__)

/* 大小写不敏感的子串查找（strcasestr 是 GNU 扩展，iOS 上没有） */
static const char *find_ci(const char *hay, const char *needle) {
    if (!*needle) return hay;
    size_t nl = strlen(needle);
    for (const char *p = hay; *p; p++) {
        if (strncasecmp(p, needle, nl) == 0) return p;
    }
    return NULL;
}

/* ───────────────────────── MD5 ───────────────────────── */

typedef struct {
    uint32_t a, b, c, d;
    uint64_t len;
    unsigned char buf[64];
} MD5_CTX;

static uint32_t rol(uint32_t x, int c) { return (x << c) | (x >> (32 - c)); }

static void md5_block(MD5_CTX *ctx, const unsigned char *p) {
    static const uint32_t K[64] = {
        0xd76aa478, 0xe8c7b756, 0x242070db, 0xc1bdceee, 0xf57c0faf, 0x4787c62a,
        0xa8304613, 0xfd469501, 0x698098d8, 0x8b44f7af, 0xffff5bb1, 0x895cd7be,
        0x6b901122, 0xfd987193, 0xa679438e, 0x49b40821, 0xf61e2562, 0xc040b340,
        0x265e5a51, 0xe9b6c7aa, 0xd62f105d, 0x02441453, 0xd8a1e681, 0xe7d3fbc8,
        0x21e1cde6, 0xc33707d6, 0xf4d50d87, 0x455a14ed, 0xa9e3e905, 0xfcefa3f8,
        0x676f02d9, 0x8d2a4c8a, 0xfffa3942, 0x8771f681, 0x6d9d6122, 0xfde5380c,
        0xa4beea44, 0x4bdecfa9, 0xf6bb4b60, 0xbebfbc70, 0x289b7ec6, 0xeaa127fa,
        0xd4ef3085, 0x04881d05, 0xd9d4d039, 0xe6db99e5, 0x1fa27cf8, 0xc4ac5665,
        0xf4292244, 0x432aff97, 0xab9423a7, 0xfc93a039, 0x655b59c3, 0x8f0ccc92,
        0xffeff47d, 0x85845dd1, 0x6fa87e4f, 0xfe2ce6e0, 0xa3014314, 0x4e0811a1,
        0xf7537e82, 0xbd3af235, 0x2ad7d2bb, 0xeb86d391};
    static const int S[64] = {7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22,
                              5, 9,  14, 20, 5, 9,  14, 20, 5, 9,  14, 20, 5, 9,  14, 20,
                              4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23,
                              6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21};
    uint32_t M[16];
    for (int i = 0; i < 16; i++)
        M[i] = (uint32_t)p[i * 4] | ((uint32_t)p[i * 4 + 1] << 8) |
               ((uint32_t)p[i * 4 + 2] << 16) | ((uint32_t)p[i * 4 + 3] << 24);
    uint32_t A = ctx->a, B = ctx->b, C = ctx->c, D = ctx->d;
    for (int i = 0; i < 64; i++) {
        uint32_t F;
        int g;
        if (i < 16)      { F = (B & C) | (~B & D); g = i; }
        else if (i < 32) { F = (D & B) | (~D & C); g = (5 * i + 1) % 16; }
        else if (i < 48) { F = B ^ C ^ D;          g = (3 * i + 5) % 16; }
        else             { F = C ^ (B | ~D);       g = (7 * i) % 16; }
        uint32_t tmp = D;
        D = C;
        C = B;
        B = B + rol(A + F + K[i] + M[g], S[i]);
        A = tmp;
    }
    ctx->a += A; ctx->b += B; ctx->c += C; ctx->d += D;
}

static void md5_str(const char *s, char out[33]) {
    MD5_CTX ctx = {0x67452301, 0xefcdab89, 0x98badcfe, 0x10325476, 0, {0}};
    size_t n = strlen(s);
    const unsigned char *p = (const unsigned char *)s;
    size_t i = 0;
    while (i + 64 <= n) { md5_block(&ctx, p + i); i += 64; }
    unsigned char tail[128];
    memset(tail, 0, sizeof(tail));
    size_t rem = n - i;
    memcpy(tail, p + i, rem);
    tail[rem] = 0x80;
    size_t padlen = (rem < 56) ? 64 : 128;
    uint64_t bits = (uint64_t)n * 8;
    for (int k = 0; k < 8; k++) tail[padlen - 8 + k] = (unsigned char)(bits >> (8 * k));
    md5_block(&ctx, tail);
    if (padlen == 128) md5_block(&ctx, tail + 64);
    unsigned char dig[16];
    uint32_t vals[4] = {ctx.a, ctx.b, ctx.c, ctx.d};
    for (int k = 0; k < 4; k++)
        for (int j = 0; j < 4; j++) dig[k * 4 + j] = (unsigned char)(vals[k] >> (8 * j));
    for (int k = 0; k < 16; k++) sprintf(out + k * 2, "%02x", dig[k]);
    out[32] = 0;
}

/* ───────────────────────── 工具 ───────────────────────── */

static int client_is_tesla(const char *name) {
    static const char *exact[] = {"mothership.vn.teslamotors.com", NULL};
    for (int i = 0; exact[i]; i++)
        if (strcasecmp(name, exact[i]) == 0) return 1;
    size_t n = strlen(name);
    const char *suf = ".teslamotors.com";
    size_t sn = strlen(suf);
    if (n >= sn && strcasecmp(name + n - sn, suf) == 0) return 1;
    return 0;
}

/* ───────────────────────── DNS ───────────────────────── */

static void *dns_thread(void *arg) {
    (void)arg;
    int fd = socket(AF_INET, SOCK_DGRAM, 0);
    if (fd < 0) { LOG("DNS socket 失败: %s", strerror(errno)); return NULL; }

    int on = 1;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &on, sizeof(on));

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_port = htons((uint16_t)g_dns_port);
    addr.sin_addr.s_addr = htonl(INADDR_ANY);

    if (bind(fd, (struct sockaddr *)&addr, sizeof(addr)) < 0) {
        LOG("DNS 绑 %d 失败: %s（53 需要 root）", g_dns_port, strerror(errno));
        close(fd);
        return NULL;
    }
    LOG("DNS 已启动 udp/%d，*.teslamotors.com → %s", g_dns_port, g_answer);

    unsigned char q[1500];
    for (;;) {
        struct sockaddr_in peer;
        socklen_t plen = sizeof(peer);
        ssize_t n = recvfrom(fd, q, sizeof(q), 0, (struct sockaddr *)&peer, &plen);
        if (n < 13) continue;

        /* 解析 qname */
        char name[256];
        int i = 12, nl = 0, ok = 1;
        while (i < n) {
            int ln = q[i];
            if (ln == 0) { i++; break; }
            if (ln & 0xC0) { ok = 0; break; }
            if (i + 1 + ln > n) { ok = 0; break; }
            if (nl + ln + 2 > (int)sizeof(name)) { ok = 0; break; }
            if (nl) name[nl++] = '.';
            memcpy(name + nl, q + i + 1, (size_t)ln);
            nl += ln;
            i += 1 + ln;
        }
        if (!ok) continue;
        name[nl] = 0;
        if (!client_is_tesla(name)) continue;

        int qend = i + 4;             /* qtype + qclass */
        if (qend > n) continue;
        int qtype = (q[qend - 4] << 8) | q[qend - 3];

        unsigned char r[600];
        memset(r, 0, sizeof(r));
        r[0] = q[0]; r[1] = q[1];
        r[2] = 0x81; r[3] = 0x80;
        r[5] = 0x01;                   /* QDCOUNT = 1 */
        memcpy(r + 12, q + 12, (size_t)(qend - 12));
        int rl = qend;

        if (qtype == 1) {              /* A 记录 */
            r[7] = 0x01;               /* ANCOUNT = 1 */
            r[rl++] = 0xC0; r[rl++] = 0x0C;
            r[rl++] = 0x00; r[rl++] = 0x01;   /* TYPE A */
            r[rl++] = 0x00; r[rl++] = 0x01;   /* CLASS IN */
            r[rl++] = 0x00; r[rl++] = 0x00; r[rl++] = 0x00; r[rl++] = 0x3C; /* TTL 60 */
            r[rl++] = 0x00; r[rl++] = 0x04;
            struct in_addr ia;
            if (inet_pton(AF_INET, g_answer, &ia) != 1) continue;
            memcpy(r + rl, &ia.s_addr, 4);
            rl += 4;
        }
        /* qtype != 1 时只回空应答（ANCOUNT=0） */

        sendto(fd, r, (size_t)rl, 0, (struct sockaddr *)&peer, plen);
    }
    return NULL;
}

/* ───────────────────────── HTTP 4567 ───────────────────────── */

static ssize_t read_request(int fd, char *buf, size_t cap) {
    size_t total = 0;
    while (total < cap - 1) {
        ssize_t n = read(fd, buf + total, cap - 1 - total);
        if (n <= 0) break;
        total += (size_t)n;
        buf[total] = 0;
        if (strstr(buf, "\r\n\r\n")) {
            const char *cl = find_ci(buf, "content-length:");
            if (cl) {
                long want = strtol(cl + 15, NULL, 10);
                char *hdr_end = strstr(buf, "\r\n\r\n") + 4;
                size_t have = total - (size_t)(hdr_end - buf);
                if ((long)have >= want) break;
            } else {
                break;
            }
        }
    }
    return (ssize_t)total;
}

static void *http_thread(void *arg) {
    (void)arg;
    int lfd = socket(AF_INET, SOCK_STREAM, 0);
    if (lfd < 0) { LOG("HTTP socket 失败: %s", strerror(errno)); return NULL; }
    int on = 1;
    setsockopt(lfd, SOL_SOCKET, SO_REUSEADDR, &on, sizeof(on));

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_port = htons((uint16_t)g_http_port);
    addr.sin_addr.s_addr = htonl(INADDR_ANY);

    if (bind(lfd, (struct sockaddr *)&addr, sizeof(addr)) < 0) {
        LOG("HTTP 绑 %d 失败: %s", g_http_port, strerror(errno));
        close(lfd);
        return NULL;
    }
    if (listen(lfd, 16) < 0) { LOG("HTTP listen 失败"); close(lfd); return NULL; }
    LOG("HTTP 已启动 0.0.0.0:%d（配置应答）", g_http_port);

    for (;;) {
        struct sockaddr_in peer;
        socklen_t plen = sizeof(peer);
        int c = accept(lfd, (struct sockaddr *)&peer, &plen);
        if (c < 0) continue;

        char req[8192];
        ssize_t n = read_request(c, req, sizeof(req));
        if (n <= 0) { close(c); continue; }

        char ip[INET_ADDRSTRLEN] = "?";
        inet_ntop(AF_INET, &peer.sin_addr, ip, sizeof(ip));

        int hit = (strstr(req, "/feature_configuration") != NULL);
        if (hit && g_reply) {
            size_t blen = strlen(g_payload);
            char head[512];
            int hl = snprintf(head, sizeof(head),
                              "HTTP/1.1 200 OK\r\n"
                              "Content-Type: application/json\r\n"
                              "Content-Length: %zu\r\n"
                              "X-Checksum: %s\r\n"
                              "Cache-Control: no-store\r\n"
                              "Connection: close\r\n\r\n",
                              blen, g_md5);
            ssize_t w1 = write(c, head, (size_t)hl);
            ssize_t w2 = write(c, g_payload, blen);
            (void)w1; (void)w2;
            LOG("★ 命中 %s POST /feature_configuration → %zuB", ip, blen);
        } else {
            const char *nf = "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
            ssize_t w = write(c, nf, strlen(nf));
            (void)w;
            if (hit) LOG("观察 %s /feature_configuration", ip);
        }
        close(c);
    }
    return NULL;
}

/* ───────────────────────── main ───────────────────────── */

int main(int argc, char **argv) {
    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--answer") && i + 1 < argc) {
            snprintf(g_answer, sizeof(g_answer), "%s", argv[++i]);
        } else if (!strcmp(argv[i], "--http") && i + 1 < argc) {
            g_http_port = atoi(argv[++i]);
        } else if (!strcmp(argv[i], "--dns") && i + 1 < argc) {
            g_dns_port = atoi(argv[++i]);
        } else if (!strcmp(argv[i], "--observe")) {
            g_reply = 0;
        } else if (!strcmp(argv[i], "--help") || !strcmp(argv[i], "-h")) {
            printf("tesladrug-engine [--answer 172.20.10.1] [--http 4567] [--dns 53] [--observe]\n");
            return 0;
        }
    }

    md5_str(g_payload, g_md5);

    LOG("==============================================");
    LOG(" tesladrug-engine（C 版，无需运行时）");
    LOG("==============================================");
    LOG("应答地址 %s   模式 %s", g_answer, g_reply ? "reply" : "observe");
    LOG("payload %zu 字节   md5 %s", strlen(g_payload), g_md5);
    LOG("uid=%d%s", (int)getuid(), getuid() == 0 ? "" : "（不是 0，53 会绑不上，用 sudo）");

    signal(SIGPIPE, SIG_IGN);

    pthread_t td, th;
    pthread_create(&td, NULL, dns_thread, NULL);
    pthread_create(&th, NULL, http_thread, NULL);

    LOG("在跑。Ctrl+C 停止。");

    for (;;) sleep(3600);
    return 0;
}
