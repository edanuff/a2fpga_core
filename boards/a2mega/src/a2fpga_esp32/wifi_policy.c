/* wifi_policy.c -- see wifi_policy.h. */
#include "wifi_policy.h"
#include "settings.h"

void wifi_policy_init(wifi_policy_t *p, uint32_t now_ms)
{
    p->want = true;
    p->wire = false;
    p->edge_ms = now_ms;
}

bool wifi_policy_step(wifi_policy_t *p, uint8_t mode, bool wire_ready, uint32_t now_ms)
{
    /* the wire is tracked in every mode, so a switch to AUTO acts on how
     * long it has really been up or down */
    if (wire_ready != p->wire) {
        p->wire = wire_ready;
        p->edge_ms = now_ms;
    }
    if (mode == A2_WIFI_ON) {
        p->want = true;
    } else if (mode == A2_WIFI_OFF) {
        p->want = false;
    } else {
        uint32_t held = now_ms - p->edge_ms;      /* wrap-safe */
        if (p->wire && held >= WIFI_POLICY_OFF_MS)       p->want = false;
        else if (!p->wire && held >= WIFI_POLICY_ON_MS)  p->want = true;
        /* inside a hold: keep the last answer */
    }
    return p->want;
}
