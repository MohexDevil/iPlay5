// SPDX-License-Identifier: LicenseRef-AGPL-3.0-only-OpenSSL
#include <assert.h>
#include <netdb.h>
#include <poll.h>
#include <pthread.h>
#include <stdio.h>
#include <string.h>
#include <sys/resource.h>

static int fixture_getaddrinfo(const char *host, const char *service,
        const struct addrinfo *hints, struct addrinfo **result)
{
    // Route the fixture's advertised public counterpart to a loopback peer.
    if (host && strcmp(host, "1.2.3.5") == 0)
        host = "127.0.0.1";
    return getaddrinfo(host, service, hints, result);
}

#define getaddrinfo fixture_getaddrinfo
#include "remote/holepunch.c"
#undef getaddrinfo

enum { PROBES = 4, MAPPED_PORT = 49001 };

typedef struct {
    int fd;
    bool forced;
    bool constrained;
    uint16_t main_port;
    uint16_t selected_port;
} Peer;

static void receive_datagram(int fd, void *bytes, size_t count, struct sockaddr_in *from)
{
    struct pollfd ready = { .fd = fd, .events = POLLIN };
    assert(poll(&ready, 1, 3000) == 1);
    socklen_t length = sizeof(*from);
    assert(recvfrom(fd, bytes, count, 0, (struct sockaddr *)from, &length) == (ssize_t)count);
}

static void send_datagram(int fd, const void *bytes, size_t count, struct sockaddr_in *to)
{
    assert(sendto(fd, bytes, count, 0, (struct sockaddr *)to, sizeof(*to)) == (ssize_t)count);
}

static void *run_peer(void *context)
{
    Peer *peer = context;
    struct sockaddr_in sender;
    uint8_t binding[20];
    receive_datagram(peer->fd, binding, sizeof(binding), &sender);
    assert(binding[0] == 0 && binding[1] == 1);
    peer->main_port = ntohs(sender.sin_port);

    uint8_t stun[32] = {0x01, 0x01, 0, 12};
    memcpy(stun + 4, binding + 4, 16);
    stun[21] = 1;
    stun[23] = 8;
    stun[25] = 1;
    memcpy(stun + 26, &sender.sin_port, sizeof(sender.sin_port));
    assert(inet_pton(AF_INET, "1.2.3.4", stun + 28) == 1);
    send_datagram(peer->fd, stun, sizeof(stun), &sender);

    struct sockaddr_in chosen = {0};
    uint8_t chosen_request[88];
    uint16_t ports[1 + RANDOM_ALLOCATION_SOCKS_NUMBER];
    unsigned expected = peer->constrained ? 1 + RANDOM_ALLOCATION_SOCKS_NUMBER : (peer->forced ? 1 + PROBES : 1);
    for (unsigned i = 0; i < expected; i++)
    {
        if (peer->constrained && i > 1)
        {
            // The actual pool depends on descriptors inherited by the process.
            // Finish before the first 500 ms retransmission of the main socket.
            struct pollfd ready = { .fd = peer->fd, .events = POLLIN };
            if (poll(&ready, 1, 100) == 0)
            {
                assert(i < 64);
                int spare[8];
                for (int k = 0; k < 8; k++)
                    assert((spare[k] = dup(peer->fd)) >= 0);
                for (int k = 0; k < 8; k++)
                    close(spare[k]);
                break;
            }
        }
        uint8_t request[88];
        receive_datagram(peer->fd, request, sizeof(request), &sender);
        assert(request[0] == 0x06);
        ports[i] = ntohs(sender.sin_port);
        for (unsigned j = 0; j < i; j++)
            assert(ports[j] != ports[i]);
        if ((ports[i] == peer->main_port) == !peer->forced)
        {
            chosen = sender;
            memcpy(chosen_request, request, sizeof(chosen_request));
        }
    }
    peer->selected_port = ntohs(chosen.sin_port);
    assert(peer->selected_port != 0);

    // Ignore a stray STUN datagram, answer the probe and then accept the reply.
    send_datagram(peer->fd, stun, sizeof(stun), &chosen);
    uint8_t request[88] = {0x06};
    send_datagram(peer->fd, request, sizeof(request), &chosen);
    uint8_t reply[88];
    receive_datagram(peer->fd, reply, sizeof(reply), &sender);
    assert(reply[0] == 0x07 && sender.sin_port == chosen.sin_port);

    if (peer->forced)
    {
        // Interleave a reverse probe on the primary before the console
        // acknowledges the auxiliary socket. Only the latter completes.
        receive_datagram(peer->fd, reply, sizeof(reply), &sender);
        assert(reply[0] == 0x06 && sender.sin_port == chosen.sin_port);
        struct sockaddr_in other = chosen;
        other.sin_port = htons(peer->main_port);
        send_datagram(peer->fd, request, sizeof(request), &other);
        receive_datagram(peer->fd, reply, sizeof(reply), &sender);
        assert(reply[0] == 0x07 && sender.sin_port == other.sin_port);
    }

    chosen_request[0] = 0x07;
    uint8_t encoded_mapping[] = {1 ^ 0x12, 2 ^ 0x34, 3 ^ 0x56, 4 ^ 0x78,
        (MAPPED_PORT >> 8) ^ 0x12, (MAPPED_PORT & 0xff) ^ 0x34};
    memcpy(chosen_request + 0x50, encoded_mapping, sizeof(encoded_mapping));
    send_datagram(peer->fd, chosen_request, sizeof(chosen_request), &chosen);
    return NULL;
}

static void exercise(bool forced, bool constrained)
{
    Peer peer = { .fd = socket(AF_INET, SOCK_DGRAM, 0), .forced = forced, .constrained = constrained };
    assert(peer.fd >= 0);
    struct sockaddr_in server = { .sin_family = AF_INET, .sin_addr.s_addr = htonl(INADDR_LOOPBACK) };
    assert(bind(peer.fd, (struct sockaddr *)&server, sizeof(server)) == 0);
    socklen_t length = sizeof(server);
    assert(getsockname(peer.fd, (struct sockaddr *)&server, &length) == 0);

    ChiakiLog log;
    chiaki_log_init(&log, 0, NULL, NULL);
    Session session = {
        .log = &log,
        .console_type = CHIAKI_HOLEPUNCH_CONSOLE_TYPE_PS5,
        .ipv4_sock = CHIAKI_INVALID_SOCKET,
        .ipv6_sock = CHIAKI_INVALID_SOCKET,
        .sid_console = 0x1234,
        .sid_local = 0x5678,
        .force_port_guessing = forced,
        .port_guessing_count = 5,
        .port_guessing_socks = constrained ? RANDOM_ALLOCATION_SOCKS_NUMBER : PROBES,
        .stun_server_list = {{ .host = "127.0.0.1", .port = ntohs(server.sin_port) }},
        .num_stun_servers = 1,
    };
    assert(chiaki_mutex_init(&session.stop_mutex, false) == CHIAKI_ERR_SUCCESS);
    assert(chiaki_stop_pipe_init(&session.select_pipe) == CHIAKI_ERR_SUCCESS);
    pthread_t thread;
    assert(pthread_create(&thread, NULL, run_peer, &peer) == 0);

    assert(holepunch_session_create_offer(&session) == CHIAKI_ERR_SUCCESS);
    int32_t increment = -20;
    bool random = true;
    assert(chiaki_holepunch_session_get_stun_allocation(&session, &increment, &random));
    assert(increment == 0 && !random && session.offer_probe_sockets == forced);
    const ConnectionRequest *offer = session.our_offer_msg->conn_request;
    assert(offer->candidates[0].port == session.local_port_ctrl);
    assert(offer->candidates[0].type == (forced ? CANDIDATE_TYPE_STUN : CANDIDATE_TYPE_STATIC));
    assert(offer->num_candidates >= (forced ? 5 : 1));

    Candidate console = { .type = CANDIDATE_TYPE_STUN, .addr = "1.2.3.5", .port = ntohs(server.sin_port) };
    chiaki_socket_t selected = CHIAKI_INVALID_SOCKET;
    Candidate negotiated;
    assert(check_candidates(&session, session.local_candidates, &console, 1, &selected, &negotiated)
            == CHIAKI_ERR_SUCCESS);
    assert(pthread_join(thread, NULL) == 0);
    assert((peer.selected_port == peer.main_port) == !forced);
    assert(negotiated.type == CANDIDATE_TYPE_STUN);
    assert(negotiated.port_mapped == MAPPED_PORT && strcmp(negotiated.addr_mapped, "1.2.3.4") == 0);
    struct sockaddr_in local;
    length = sizeof(local);
    assert(getsockname(selected, (struct sockaddr *)&local, &length) == 0);
    assert(ntohs(local.sin_port) == peer.selected_port);

    close(selected);
    close(peer.fd);
    session_message_free(session.our_offer_msg);
    free(session.local_candidates);
    chiaki_stop_pipe_fini(&session.select_pipe);
    chiaki_mutex_fini(&session.stop_mutex);
}

static void exercise_handoff(void)
{
    int pair[2];
    assert(socketpair(AF_UNIX, SOCK_DGRAM, 0, pair) == 0);
    Candidate candidate = { .addr = "127.0.0.1", .port = 5000 };
    ChiakiLog log;
    chiaki_log_init(&log, 0, NULL, NULL);
    Session session = { .log = &log };
    assert(chiaki_stop_pipe_init(&session.select_pipe) == CHIAKI_ERR_SUCCESS);

    assert(receive_request_send_response_ps(&session, &pair[0], &candidate, true) == CHIAKI_ERR_SUCCESS);

    const uint8_t probe[88] = { 0x06, 0, 0, 0 };
    const uint8_t rudp[14] = { 0xc0, 0x0e, 0x24, 0x4f, 0x24, 0x4f, 0x24, 0x30 };
    // Service the queued reverse probe without consuming the RUDP packet.
    assert(send(pair[1], probe, sizeof(probe), 0) == sizeof(probe));
    assert(send(pair[1], rudp, sizeof(rudp), 0) == sizeof(rudp));
    assert(receive_request_send_response_ps(&session, &pair[0], &candidate, true) == CHIAKI_ERR_SUCCESS);
    uint8_t packet[128];
    assert(recv(pair[1], packet, sizeof(packet), MSG_DONTWAIT) == sizeof(probe));
    assert(packet[0] == 0x07);
    assert(recv(pair[0], packet, sizeof(packet), MSG_DONTWAIT) == sizeof(rudp));
    assert(memcmp(packet, rudp, sizeof(rudp)) == 0);

    // During negotiation, discard unrelated traffic and await the reverse probe.
    const uint8_t noise[] = { 0, 1, 2 };
    assert(send(pair[1], noise, sizeof(noise), 0) == sizeof(noise));
    assert(send(pair[1], probe, sizeof(probe), 0) == sizeof(probe));
    assert(receive_request_send_response_ps(&session, &pair[0], &candidate, false) == CHIAKI_ERR_SUCCESS);
    assert(recv(pair[1], packet, sizeof(packet), MSG_DONTWAIT) == sizeof(probe));
    assert(packet[0] == 0x07);

    chiaki_stop_pipe_stop(&session.select_pipe);
    assert(receive_request_send_response_ps(&session, &pair[0], &candidate, true) == CHIAKI_ERR_CANCELED);
    chiaki_stop_pipe_fini(&session.select_pipe);
    close(pair[0]);
    close(pair[1]);
}

int main(void)
{
    exercise(false, false);
    exercise(true, false);
#if defined(__linux__)
    // Reproduce a descriptor budget below the production probe count.
    struct rlimit original;
    assert(getrlimit(RLIMIT_NOFILE, &original) == 0);
    struct rlimit constrained = original;
    constrained.rlim_cur = 64;
    assert(setrlimit(RLIMIT_NOFILE, &constrained) == 0);
    exercise(true, true);
    assert(setrlimit(RLIMIT_NOFILE, &original) == 0);
#endif
    exercise_handoff();
    puts("PSN OFFER, interleaved UDP paths, descriptor budget and RUDP socket handoff passed");
}
