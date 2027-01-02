/*
 * net_uplink -- picks the uplink for the Uthernet II (W5100 MACRAW) bridge.
 *
 * Two uplinks exist: the WiFi STA bridge (wifi_bridge.c) and a USB-Ethernet
 * adapter on USB1 (usbeth.c). Both implement the same MAC-NAT scheme, so
 * the W5100 core (w5100.c) talks to the four w5100_bridge_* hooks and this
 * module routes them: the wire wins whenever an adapter reports carrier,
 * WiFi otherwise. The module also runs the WiFi radio policy (settings
 * wifi_mode: on, off, or off while the wire carries the network). Only the
 * active uplink feeds received frames to the
 * Apple II (the other is told to stop bridging), so a broadcast never
 * arrives twice. Switching uplinks changes the NAT outer MAC; LAN peers
 * re-learn it on their next ARP, the Apple II keeps its IP.
 */
#pragma once

#include <stdint.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Service both uplinks' ingress rings and the uplink choice. Call from the
 * main loop right after w5100_poll() (same task). */
void net_uplink_poll(void);

/* Whether the WiFi radio should be running now: settings wifi_mode through
 * wifi_policy.c (AUTO = not while USB Ethernet has link and an address).
 * net_uplink_poll() stops and restarts a started bridge by it; the sketch
 * uses it to decide whether to start the bridge at all. true until the
 * first poll unless told otherwise by the setting (see the sketch). */
bool net_uplink_wifi_wanted(void);
/* "AUTO", "ON" or "OFF": the setting, not the radio's state. */
const char *net_uplink_wifi_mode_name(void);
/* Console `wifi radio [auto|on|off]`: set + save the mode (NULL or "" just
 * shows it). The main loop enacts it within a poll. out() gets one line at
 * a time without a newline. */
void net_uplink_wifi_radio_console(const char *arg, void (*out)(void *, const char *), void *ctx);

/* "USB ETHERNET", "WIFI" or "NONE" -- the uplink the Apple II is on now. */
const char *net_uplink_name(void);
/* true if either uplink has an IP for the ESP32 (servers are reachable). */
bool net_uplink_any_ip(void);

#ifdef __cplusplus
}
#endif
