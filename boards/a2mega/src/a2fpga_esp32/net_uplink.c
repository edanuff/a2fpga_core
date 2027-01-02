/*
 * net_uplink.c -- w5100.h bridge hooks routed to the active uplink
 * (USB-Ethernet when its link is up, else WiFi). See net_uplink.h.
 */
#include "net_uplink.h"
#include "w5100.h"
#include "wifi_bridge.h"
#include "usbeth.h"
#include "osd_console.h"
#include "settings.h"
#include "wifi_policy.h"

#include <stdio.h>
#include <string.h>

#include "esp_log.h"
#include "esp_timer.h"

static const char *TAG = "uplink";
static bool s_usb_active;      /* the Apple II is currently bridged over USB */
static wifi_policy_t s_wifi_policy = { .want = true };
static bool s_wifi_want = true;         /* the policy's last answer (logged on change) */

static inline bool usb_now(void) { return usbeth_link_up(); }

void w5100_bridge_tx(const uint8_t *frame, uint32_t len)
{
    if (usb_now()) usbeth_tx(frame, len);
    else           wifi_bridge_tx(frame, len);
}

bool w5100_bridge_uplink_mac(uint8_t mac[6])
{
    if (usb_now()) return usbeth_mac(mac);
    return wifi_bridge_uplink_mac(mac);
}

void w5100_bridge_set_uplink_mac(const uint8_t mac[6])
{
    /* Both uplinks keep the Apple II SHAR as their NAT inner MAC so a
     * later switch needs no re-announcement from the W5100 core. */
    usbeth_set_apple_mac(mac);
    wifi_bridge_set_apple_mac(mac);
}

void w5100_bridge_set_promiscuous(void)
{
    ESP_LOGW(TAG, "promiscuous mode not used: both uplinks run MAC NAT");
}

void net_uplink_poll(void)
{
    bool usb = usb_now();
    if (usb != s_usb_active) {
        s_usb_active = usb;
        usbeth_set_bridging(usb);
        wifi_bridge_set_bridging(!usb);
        osd_log("UTHERNET UPLINK: %s", usb ? "USB ETHERNET" : (wifi_bridge_radio_on() ? "WIFI" : "NONE"));
        ESP_LOGI(TAG, "Apple II uplink -> %s", usb ? "usb" : "wifi");
    }
    wifi_bridge_poll();
    usbeth_poll();

    /* WiFi radio policy (settings wifi_mode): the wire counts once the
     * ESP32 has an address on it, so the servers stay reachable. */
    uint8_t mode = settings()->wifi_mode;
    bool want = wifi_policy_step(&s_wifi_policy, mode, usbeth_link_up() && usbeth_got_ip(),
                                 (uint32_t)(esp_timer_get_time() / 1000));
    if (want != s_wifi_want) {
        s_wifi_want = want;
        if (wifi_bridge_started() || want)
            osd_log("WIFI: RADIO %s (%s)", want ? "ON" : "OFF",
                    mode == A2_WIFI_ON || mode == A2_WIFI_OFF ? "SETTINGS" :
                    want ? "NO USB ETHERNET" : "USB ETHERNET IS UP");
    }
    if (wifi_bridge_started() && wifi_bridge_radio_on() != want)
        wifi_bridge_set_radio(want);    /* a refusal is retried on the next poll */
}

bool net_uplink_wifi_wanted(void)
{
    /* before the first poll the policy has not run: only OFF is known */
    return s_wifi_want && settings()->wifi_mode != A2_WIFI_OFF;
}

const char *net_uplink_wifi_mode_name(void)
{
    switch (settings()->wifi_mode) {
    case A2_WIFI_ON:  return "ON";
    case A2_WIFI_OFF: return "OFF";
    default:          return "AUTO";
    }
}

void net_uplink_wifi_radio_console(const char *arg, void (*out)(void *, const char *), void *ctx)
{
    char b[96];
    int m = !arg || !arg[0] ? -2 :
            !strcmp(arg, "auto") ? A2_WIFI_AUTO :
            !strcmp(arg, "on")   ? A2_WIFI_ON :
            !strcmp(arg, "off")  ? A2_WIFI_OFF : -1;
    if (m == -1) { out(ctx, "wifi radio auto|on|off"); return; }
    if (m >= 0) {
        settings()->wifi_mode = (uint8_t)m;
        if (!settings_save()) out(ctx, "wifi: NVS save FAILED (applies until the next boot)");
    }
    snprintf(b, sizeof(b), "wifi: radio %s%s, now %s", net_uplink_wifi_mode_name(),
             settings()->wifi_mode == A2_WIFI_AUTO ? " (off while USB Ethernet is up)" : "",
             m >= 0 ? "changing" : wifi_bridge_radio_on() ? "ON" : "OFF");
    out(ctx, b);
}

const char *net_uplink_name(void)
{
    if (usb_now()) return "USB ETHERNET";
    if (wifi_bridge_radio_on()) return "WIFI";
    return "NONE";
}

bool net_uplink_any_ip(void)
{
    return usbeth_got_ip() || net_connected();
}
