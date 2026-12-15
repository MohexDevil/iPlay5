// SPDX-License-Identifier: LicenseRef-AGPL-3.0-only-OpenSSL
#include <assert.h>
#include <pthread.h>
#include <stdio.h>
#include "remote/stun.h"

// Every datagram goes to a loopback socket. The reported mappings are fixture data.
typedef struct {
	const char *address;
	uint16_t port;
	bool xored;
} Mapping;

typedef struct {
	int sockets[STUN_ALLOCATION_SAMPLES];
	size_t count;
	const Mapping *mappings;
	bool data_lookup;
} Responder;

typedef struct {
	uint8_t bytes[STUN_HEADER_SIZE];
	struct sockaddr_in client;
	socklen_t length;
} Request;

static void receive_binding(int socket, Request *request)
{
	struct pollfd fd = { .fd = socket, .events = POLLIN };
	assert(poll(&fd, 1, 3000) == 1);
	request->length = sizeof(request->client);
	assert(recvfrom(socket, request->bytes, sizeof(request->bytes), 0,
			(struct sockaddr *)&request->client, &request->length) == sizeof(request->bytes));
	assert(request->bytes[0] == 0 && request->bytes[1] == 1);
}

static void send_mapping(int socket, const Request *request, const Mapping *mapping, bool stale)
{
	uint8_t reply[32] = {0x01, 0x01, 0x00, 0x0c};
	memcpy(reply + 4, request->bytes + 4, 16);
	if (stale)
		reply[19] ^= 1;
	reply[21] = mapping->xored ? 0x20 : 0x01;
	reply[23] = 8;
	reply[25] = 1;
	reply[26] = (uint8_t)(mapping->port >> 8);
	reply[27] = (uint8_t)mapping->port;
	assert(inet_pton(AF_INET, mapping->address, reply + 28) == 1);
	if (mapping->xored)
	{
		reply[26] ^= request->bytes[4];
		reply[27] ^= request->bytes[5];
		for (size_t j = 0; j < 4; j++)
			reply[28 + j] ^= request->bytes[4 + j];
	}
	assert(sendto(socket, reply, sizeof(reply), 0,
			(const struct sockaddr *)&request->client, request->length) == sizeof(reply));
}

static void *serve_bindings(void *arg)
{
	Responder *server = arg;
	Request requests[STUN_ALLOCATION_SAMPLES];
	const Mapping unrelated = {"8.8.4.4", 48000, true};
	int wrong_source = socket(AF_INET, SOCK_DGRAM, 0);
	assert(wrong_source >= 0);
	for (size_t i = 0; i < server->count; i++)
	{
		receive_binding(server->sockets[i], &requests[i]);
		if (server->data_lookup)
		{
			send_mapping(wrong_source, &requests[i], &unrelated, false);
			send_mapping(server->sockets[i], &requests[i], &unrelated, true);
			send_mapping(server->sockets[i], &requests[i], &server->mappings[i], false);
		}
	}
	if (!server->data_lookup)
	{
		// Reverse replies to verify that allocation inference follows the request order.
		for (size_t i = server->count; i > 0; i--)
			send_mapping(server->sockets[i - 1], &requests[i - 1], &server->mappings[i - 1], false);
	}
	close(wrong_source);
	return NULL;
}

typedef enum { INVALID_MAPPING, DATA_LOOKUP, CTRL_SAMPLING } Query;

static void exercise(Query query, const Mapping *mappings, size_t count, int32_t expected_increment,
		bool expected_random)
{
	assert(count <= STUN_ALLOCATION_SAMPLES);
	Responder responder = { .mappings = mappings, .count = count, .data_lookup = query == DATA_LOOKUP };
	StunServer offered[STUN_ALLOCATION_SAMPLES];
	for (size_t i = 0; i < count; i++)
	{
		int handle = socket(AF_INET, SOCK_DGRAM, 0);
		assert(handle >= 0);
		struct sockaddr_in local = { .sin_family = AF_INET, .sin_addr.s_addr = htonl(INADDR_LOOPBACK) };
		assert(bind(handle, (struct sockaddr *)&local, sizeof(local)) == 0);
		socklen_t size = sizeof(local);
		assert(getsockname(handle, (struct sockaddr *)&local, &size) == 0);
		responder.sockets[i] = handle;
		offered[i] = (StunServer){ .host = "127.0.0.1", .port = ntohs(local.sin_port) };
	}
	// DATA can reach the last endpoint only via the production fallback list.
	for (size_t i = 0; i < sizeof(STUN_SERVERS) / sizeof(STUN_SERVERS[0]); i++)
		STUN_SERVERS[i] = offered[count - 1];

	int client = socket(AF_INET, SOCK_DGRAM, 0);
	assert(client >= 0);
	pthread_t thread;
	assert(pthread_create(&thread, NULL, serve_bindings, &responder) == 0);
	ChiakiLog log;
	chiaki_log_init(&log, 0, NULL, NULL);
	uint16_t port = 1234;
	char address[INET6_ADDRSTRLEN] = "untouched";
	if (query == INVALID_MAPPING)
	{
		StunBinding binding;
		assert(!stun_query_list(&log, client, true, offered, count, &binding, 1));
		assert(binding.port == 0);
	}
	else
	{
		if (query == DATA_LOOKUP)
			assert(stun_get_external_address(&log, address, &port, offered, count - 1, &client, true));
		else
		{
			int32_t increment = -1;
			bool random = !expected_random;
			assert(stun_port_allocation_test(&log, address, &port, &increment, &random, offered, count, &client));
			assert(increment == expected_increment && random == expected_random);
		}
		assert(strcmp(address, mappings[count - 1].address) == 0);
		assert(port == mappings[count - 1].port);
	}

	assert(pthread_join(thread, NULL) == 0);
	close(client);
	for (size_t i = 0; i < count; i++)
		close(responder.sockets[i]);
}

int main(void)
{
	const char *unusable[] = {"", "0.1.2.3", "127.0.0.1", "169.254.1.2", "172.31.255.255",
		"192.168.1.2", "100.127.255.255", "192.0.2.3", "198.19.0.1", "224.0.0.1", "255.255.255.255"};
	const char *usable[] = {"100.63.255.255", "100.128.0.0", "172.15.1.1", "172.32.1.1",
		"192.0.0.9", "192.0.0.10", "198.20.0.1"};
	for (size_t i = 0; i < sizeof(unusable) / sizeof(unusable[0]); i++)
		assert(!psn_external_ipv4(unusable[i]));
	for (size_t i = 0; i < sizeof(usable) / sizeof(usable[0]); i++)
		assert(psn_external_ipv4(usable[i]));
	const Mapping private_net = {"10.0.1.2", 41000, false};
	const Mapping shared_net = {"100.64.0.1", 42000, true};
	const Mapping zero_port = {"1.2.3.4", 0, true};
	const Mapping external = {"1.2.3.4", 43000, false};
	const Mapping external_xor = {"1.2.3.4", 43000, true};
	exercise(INVALID_MAPPING, &private_net, 1, 0, false);
	exercise(INVALID_MAPPING, &shared_net, 1, 0, false);
	exercise(INVALID_MAPPING, &zero_port, 1, 0, false);
	const Mapping data[] = {private_net, external_xor};
	exercise(DATA_LOOKUP, data, 2, 0, false);
	const Mapping preserved[] = {shared_net, external, external_xor, external_xor};
	exercise(CTRL_SAMPLING, preserved, 4, 0, false);
	const Mapping ascending[] = {external, {"1.2.3.4", 43004, true}};
	exercise(CTRL_SAMPLING, ascending, 2, 4, false);
	const Mapping descending[] = {external, {"1.2.3.4", 42998, true}, {"1.2.3.4", 42996, true},
		{"1.2.3.4", 42994, true}};
	exercise(CTRL_SAMPLING, descending, 4, -2, false);
	const Mapping random[] = {external, external_xor, {"1.2.3.4", 50000, true}};
	exercise(CTRL_SAMPLING, random, 3, 0, true);
	const Mapping multiple_ips[] = {external, {"1.2.3.4", 43020, true}, {"1.2.3.5", 55000, true}};
	exercise(CTRL_SAMPLING, multiple_ips, 3, 0, false);
	puts("Loopback STUN passed for CTRL allocation, response validation and DATA fallback");
}
