#include <jni.h>
#include <android/log.h>
#include <errno.h>
#include <linux/netlink.h>
#include <linux/neighbour.h>
#include <linux/rtnetlink.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <arpa/inet.h>
#include <sys/socket.h>
#include <sys/time.h>

#define LOG_TAG "LedLan"
#define NEIGH_BUF 65536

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
