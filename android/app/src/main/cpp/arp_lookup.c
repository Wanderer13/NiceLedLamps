#include <jni.h>
#include <android/log.h>
#include <errno.h>
#include <linux/netlink.h>
#include <linux/neighbour.h>
#include <linux/rtnetlink.h>
#include <net/if.h>
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <time.h>

#define LOG_TAG "LedLan"
#define NEIGH_BUF 65536
#define MAX_PORT_CHECKS 256

static int append_neighbor(char *out, size_t out_size, size_t *used, const char *ip, const unsigned char *mac) {
    int written = snprintf(
        out + *used,
        out_size - *used,
        "%s%s|%02x:%02x:%02x:%02x:%02x:%02x",
        *used == 0 ? "" : "\n",
        ip,
        mac[0],
        mac[1],
        mac[2],
        mac[3],
        mac[4],
        mac[5]
    );
    if (written < 0 || (size_t)written >= out_size - *used) {
        return -1;
    }
    *used += (size_t)written;
    return 0;
}

static int parse_neighbors(char *out, size_t out_size) {
    int fd = socket(AF_NETLINK, SOCK_RAW, NETLINK_ROUTE);
    if (fd < 0) {
        __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "netlink socket failed: %d", errno);
        return -1;
    }

    struct timeval timeout;
    timeout.tv_sec = 2;
    timeout.tv_usec = 0;
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof(timeout));

    struct sockaddr_nl local;
    memset(&local, 0, sizeof(local));
    local.nl_family = AF_NETLINK;
    local.nl_pid = 0;
    if (bind(fd, (struct sockaddr *)&local, sizeof(local)) < 0) {
        __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "netlink bind failed: %d", errno);
    }

    struct {
        struct nlmsghdr header;
        struct ndmsg payload;
    } request;
    memset(&request, 0, sizeof(request));
    request.header.nlmsg_len = NLMSG_LENGTH(sizeof(struct ndmsg));
    request.header.nlmsg_type = RTM_GETNEIGH;
    request.header.nlmsg_flags = NLM_F_REQUEST | NLM_F_DUMP;
    request.header.nlmsg_seq = 1;
    request.payload.ndm_family = AF_INET;

    struct sockaddr_nl kernel;
    memset(&kernel, 0, sizeof(kernel));
    kernel.nl_family = AF_NETLINK;
    kernel.nl_pid = 0;

    if (sendto(fd, &request, request.header.nlmsg_len, 0, (struct sockaddr *)&kernel, sizeof(kernel)) < 0) {
        __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "netlink dump failed: %d", errno);
        close(fd);
        return -1;
    }

    char *buffer = (char *)malloc(NEIGH_BUF);
    if (buffer == NULL) {
        close(fd);
        return -1;
    }

    size_t used = 0;
    out[0] = '\0';
    int done = 0;
    while (!done) {
        ssize_t length = recv(fd, buffer, NEIGH_BUF, 0);
        if (length < 0) {
            __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "netlink recv failed: %d", errno);
            break;
        }
        int remaining = (int)length;
        for (struct nlmsghdr *header = (struct nlmsghdr *)buffer;
             NLMSG_OK(header, remaining);
             header = NLMSG_NEXT(header, remaining)) {
            if (header->nlmsg_type == NLMSG_DONE) {
                done = 1;
                break;
            }
            if (header->nlmsg_type == NLMSG_ERROR) {
                struct nlmsgerr *error = (struct nlmsgerr *)NLMSG_DATA(header);
                __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "netlink error: %d", error->error);
                done = 1;
                break;
            }
            if (header->nlmsg_type != RTM_NEWNEIGH) {
                continue;
            }
            struct ndmsg *neighbor = (struct ndmsg *)NLMSG_DATA(header);
            if (neighbor->ndm_family != AF_INET) {
                continue;
            }
            if (neighbor->ndm_state & (NUD_FAILED | NUD_INCOMPLETE)) {
                continue;
            }
            int attr_len = RTM_PAYLOAD(header);
            char ip[INET_ADDRSTRLEN] = "";
            unsigned char mac[6] = {0};
            int have_mac = 0;
            for (struct rtattr *attr = RTM_RTA(neighbor);
                 RTA_OK(attr, attr_len);
                 attr = RTA_NEXT(attr, attr_len)) {
                if (attr->rta_type == NDA_DST && RTA_PAYLOAD(attr) >= 4) {
                    inet_ntop(AF_INET, RTA_DATA(attr), ip, sizeof(ip));
                } else if (attr->rta_type == NDA_LLADDR && RTA_PAYLOAD(attr) >= 6) {
                    memcpy(mac, RTA_DATA(attr), 6);
                    have_mac = mac[0] | mac[1] | mac[2] | mac[3] | mac[4] | mac[5];
                }
            }
            if (ip[0] != '\0' && have_mac) {
                append_neighbor(out, out_size, &used, ip, mac);
            }
        }
    }

    free(buffer);
    close(fd);
    return 0;
}

JNIEXPORT jstring JNICALL
Java_com_niceledlamps_ArpLookup_dumpNeighbors(JNIEnv *env, jclass clazz) {
    (void)clazz;
    char out[65536];
    out[0] = '\0';
    if (parse_neighbors(out, sizeof(out)) != 0) {
        return (*env)->NewStringUTF(env, "");
    }
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "netlink neighbors=%s", out[0] == '\0' ? "(none)" : out);
    return (*env)->NewStringUTF(env, out);
}

/*
 * Ties a socket to one interface. A VPN routes by app and by fwmark, so an
 * ordinary socket would leave through the tunnel and never reach the LAN.
 */
static int bind_to_interface(int fd, const char *interface_name) {
    if (interface_name[0] == '\0') return 0;
    if (setsockopt(fd, SOL_SOCKET, SO_BINDTODEVICE, interface_name, (socklen_t)strlen(interface_name) + 1) == 0) {
        return 0;
    }
    return errno;
}

static void copy_string(JNIEnv *env, jstring value, char *out, size_t out_size) {
    out[0] = '\0';
    if (value == NULL) return;
    const char *chars = (*env)->GetStringUTFChars(env, value, NULL);
    if (chars == NULL) return;
    snprintf(out, out_size, "%s", chars);
    (*env)->ReleaseStringUTFChars(env, value, chars);
}

/*
 * Sends one byte to every address from first to last (host byte order). The
 * reply does not matter: the kernel has to resolve each address with ARP, so
 * every device that is on the network lands in the neighbor table.
 * Returns 0 or the errno that stopped the sweep.
 */
JNIEXPORT jint JNICALL
Java_com_niceledlamps_ArpLookup_sweep(JNIEnv *env, jobject self, jstring interface_name, jlong first, jlong last) {
    (void)self;
    char name[IFNAMSIZ];
    copy_string(env, interface_name, name, sizeof(name));

    int fd = socket(AF_INET, SOCK_DGRAM | SOCK_CLOEXEC, 0);
    if (fd < 0) return errno;
    int bind_error = bind_to_interface(fd, name);
    if (bind_error != 0) {
        __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "bind to %s failed: %d", name, bind_error);
        close(fd);
        return bind_error;
    }

    struct sockaddr_in target;
    memset(&target, 0, sizeof(target));
    target.sin_family = AF_INET;
    target.sin_port = htons(9);
    const char payload = 0;
    int sent = 0;
    int last_error = 0;
    for (jlong address = first; address <= last; address++) {
        target.sin_addr.s_addr = htonl((uint32_t)address);
        if (sendto(fd, &payload, 1, MSG_DONTWAIT, (struct sockaddr *)&target, sizeof(target)) == 1) {
            sent++;
        } else {
            last_error = errno;
        }
        usleep(2000);
    }
    close(fd);
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "sweep on %s sent=%d last_error=%d", name, sent, last_error);
    return sent > 0 ? 0 : last_error;
}

/*
 * Tries one TCP port on every address in a newline-separated list, all at once.
 * Returns the addresses that accepted, newline-separated.
 */
JNIEXPORT jstring JNICALL
Java_com_niceledlamps_ArpLookup_openPorts(
    JNIEnv *env,
    jobject self,
    jstring interface_name,
    jstring addresses,
    jint port,
    jint timeout_ms
) {
    (void)self;
    char name[IFNAMSIZ];
    copy_string(env, interface_name, name, sizeof(name));
    char list[MAX_PORT_CHECKS * INET_ADDRSTRLEN];
    copy_string(env, addresses, list, sizeof(list));

    struct pollfd polls[MAX_PORT_CHECKS];
    char ips[MAX_PORT_CHECKS][INET_ADDRSTRLEN];
    int open[MAX_PORT_CHECKS];
    int count = 0;
    char *state = NULL;
    for (char *ip = strtok_r(list, "\n", &state);
         ip != NULL && count < MAX_PORT_CHECKS;
         ip = strtok_r(NULL, "\n", &state)) {
        struct sockaddr_in target;
        memset(&target, 0, sizeof(target));
        target.sin_family = AF_INET;
        target.sin_port = htons((uint16_t)port);
        if (inet_pton(AF_INET, ip, &target.sin_addr) != 1) continue;
        int fd = socket(AF_INET, SOCK_STREAM | SOCK_NONBLOCK | SOCK_CLOEXEC, 0);
        if (fd < 0) continue;
        if (bind_to_interface(fd, name) != 0) {
            close(fd);
            continue;
        }
        int result = connect(fd, (struct sockaddr *)&target, sizeof(target));
        if (result != 0 && errno != EINPROGRESS) {
            close(fd);
            continue;
        }
        polls[count].fd = fd;
        polls[count].events = POLLOUT;
        polls[count].revents = 0;
        open[count] = result == 0;
        snprintf(ips[count], sizeof(ips[count]), "%s", ip);
        count++;
    }

    struct timespec started;
    clock_gettime(CLOCK_MONOTONIC, &started);
    int waiting = count;
    while (waiting > 0) {
        struct timespec now;
        clock_gettime(CLOCK_MONOTONIC, &now);
        long elapsed = (now.tv_sec - started.tv_sec) * 1000 + (now.tv_nsec - started.tv_nsec) / 1000000;
        if (elapsed >= timeout_ms) break;
        if (poll(polls, (nfds_t)count, (int)(timeout_ms - elapsed)) <= 0) break;
        for (int i = 0; i < count; i++) {
            if (polls[i].fd < 0 || polls[i].revents == 0) continue;
            int error = 0;
            socklen_t length = sizeof(error);
            if (getsockopt(polls[i].fd, SOL_SOCKET, SO_ERROR, &error, &length) == 0 && error == 0 &&
                (polls[i].revents & POLLOUT)) {
                open[i] = 1;
            }
            close(polls[i].fd);
            polls[i].fd = -1;
            waiting--;
        }
    }

    char out[MAX_PORT_CHECKS * INET_ADDRSTRLEN];
    size_t used = 0;
    out[0] = '\0';
    for (int i = 0; i < count; i++) {
        if (polls[i].fd >= 0) close(polls[i].fd);
        if (!open[i]) continue;
        used += (size_t)snprintf(out + used, sizeof(out) - used, "%s%s", used == 0 ? "" : "\n", ips[i]);
    }
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "port %d checked=%d open=%s", port, count, used == 0 ? "(none)" : out);
    return (*env)->NewStringUTF(env, out);
}
