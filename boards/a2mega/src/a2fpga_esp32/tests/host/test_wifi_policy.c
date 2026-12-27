/*
 * Host tests for the WiFi radio policy (wifi_policy.c): ON / OFF are
 * unconditional, AUTO follows the USB-Ethernet wire with a hold each way.
 */
#include <stdio.h>
#include "settings.h"
#include "wifi_policy.h"

static int fails = 0;
#define CHECK(c) do { if (!(c)) { fails++; printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); } } while (0)

static void test_fixed_modes(void)
{
    wifi_policy_t p; wifi_policy_init(&p, 0);
    CHECK(wifi_policy_step(&p, A2_WIFI_ON, false, 10));
    CHECK(wifi_policy_step(&p, A2_WIFI_ON, true, 60000));      /* wire never matters */
    CHECK(!wifi_policy_step(&p, A2_WIFI_OFF, true, 60010));
    CHECK(!wifi_policy_step(&p, A2_WIFI_OFF, false, 120000));
}

static void test_auto_follows_wire(void)
{
    wifi_policy_t p; wifi_policy_init(&p, 1000);
    CHECK(wifi_policy_step(&p, A2_WIFI_AUTO, false, 1000));    /* boot: radio on */
    CHECK(wifi_policy_step(&p, A2_WIFI_AUTO, false, 90000));
    /* wire comes up: still on inside the hold, off after it */
    CHECK(wifi_policy_step(&p, A2_WIFI_AUTO, true, 100000));
    CHECK(wifi_policy_step(&p, A2_WIFI_AUTO, true, 100000 + WIFI_POLICY_OFF_MS - 1));
    CHECK(!wifi_policy_step(&p, A2_WIFI_AUTO, true, 100000 + WIFI_POLICY_OFF_MS));
    CHECK(!wifi_policy_step(&p, A2_WIFI_AUTO, true, 500000));
    /* cable pulled: stays off inside the hold, back on after it */
    CHECK(!wifi_policy_step(&p, A2_WIFI_AUTO, false, 600000));
    CHECK(!wifi_policy_step(&p, A2_WIFI_AUTO, false, 600000 + WIFI_POLICY_ON_MS - 1));
    CHECK(wifi_policy_step(&p, A2_WIFI_AUTO, false, 600000 + WIFI_POLICY_ON_MS));
}

/* a blip shorter than the hold (hub-port power cycle) does not move the radio */
static void test_auto_rides_out_blips(void)
{
    wifi_policy_t p; wifi_policy_init(&p, 0);
    wifi_policy_step(&p, A2_WIFI_AUTO, true, 0);
    CHECK(!wifi_policy_step(&p, A2_WIFI_AUTO, true, 10000));   /* off on the wire */
    CHECK(!wifi_policy_step(&p, A2_WIFI_AUTO, false, 20000));  /* wire drops ... */
    CHECK(!wifi_policy_step(&p, A2_WIFI_AUTO, true, 21000));   /* ... and is back in 1 s */
    CHECK(!wifi_policy_step(&p, A2_WIFI_AUTO, true, 30000));
    /* and a wire that flaps before the off hold never turns the radio off */
    wifi_policy_init(&p, 0);
    for (uint32_t t = 0; t < 60000; t += 2000)
        CHECK(wifi_policy_step(&p, A2_WIFI_AUTO, (t / 2000) & 1, t));
}

/* changing the setting acts on how long the wire has really been there */
static void test_mode_changes(void)
{
    wifi_policy_t p; wifi_policy_init(&p, 0);
    wifi_policy_step(&p, A2_WIFI_ON, true, 1000);
    CHECK(wifi_policy_step(&p, A2_WIFI_ON, true, 50000));
    CHECK(!wifi_policy_step(&p, A2_WIFI_AUTO, true, 50001));   /* wire long up: off at once */
    CHECK(wifi_policy_step(&p, A2_WIFI_ON, true, 50002));      /* and ON brings it straight back */
    wifi_policy_init(&p, 0);
    CHECK(!wifi_policy_step(&p, A2_WIFI_OFF, false, 40000));
    CHECK(wifi_policy_step(&p, A2_WIFI_AUTO, false, 40001));   /* no wire: on at once */
    CHECK(wifi_policy_step(&p, 77, false, 40002));             /* unknown value = AUTO */
}

static void test_wraparound(void)
{
    wifi_policy_t p; wifi_policy_init(&p, 0xFFFFF000u);
    wifi_policy_step(&p, A2_WIFI_AUTO, true, 0xFFFFF800u);
    CHECK(wifi_policy_step(&p, A2_WIFI_AUTO, true, 0xFFFFFFFFu));
    CHECK(!wifi_policy_step(&p, A2_WIFI_AUTO, true, 0xFFFFF800u + WIFI_POLICY_OFF_MS));
}

int main(void)
{
    test_fixed_modes();
    test_auto_follows_wire();
    test_auto_rides_out_blips();
    test_mode_changes();
    test_wraparound();
    if (fails) { printf("test_wifi_policy: %d FAILED\n", fails); return 1; }
    printf("test_wifi_policy: all passed\n");
    return 0;
}
