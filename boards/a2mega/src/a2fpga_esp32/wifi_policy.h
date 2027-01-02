/*
 * wifi_policy -- should the WiFi radio be running? Pure (no ESP-IDF), host
 * tested in tests/host/test_wifi_policy.c; net_uplink.c enacts the answer.
 *
 * The setting (settings.h wifi_mode) is ON, OFF or AUTO. AUTO keeps the
 * radio on until a USB-Ethernet adapter has carried the network (link and
 * an address for the ESP32) for WIFI_POLICY_OFF_MS, and turns it back on
 * once the wire has been gone for WIFI_POLICY_ON_MS. The two holds keep a
 * hub-port power cycle or a renegotiating switch port from bouncing the
 * radio, and "an address" keeps the telnet/FTP servers reachable: a wire
 * with link but no DHCP answer leaves WiFi up.
 */
#pragma once

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define WIFI_POLICY_OFF_MS 5000u   /* wire good this long -> radio off */
#define WIFI_POLICY_ON_MS  3000u   /* wire gone this long -> radio on  */

typedef struct {
    bool     want;        /* the last answer */
    bool     wire;        /* the last wire state seen */
    uint32_t edge_ms;     /* when the wire state last changed */
} wifi_policy_t;

/* Starts with the radio wanted and no wire. */
void wifi_policy_init(wifi_policy_t *p, uint32_t now_ms);

/* mode: A2_WIFI_* (an unknown value is treated as AUTO). wire_ready: the
 * USB-Ethernet uplink has link and an address. Returns whether the radio
 * should run now. Call every poll; now_ms may wrap. */
bool wifi_policy_step(wifi_policy_t *p, uint8_t mode, bool wire_ready, uint32_t now_ms);

#ifdef __cplusplus
}
#endif
