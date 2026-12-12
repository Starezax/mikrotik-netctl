# Survival tests on hardware (2026-12-10)

Setup: the hardware lab from `hardware-setup.md`: 3 × hEX S sites, INET hEX as internet + ISP-A/B/C,
RELAY1/RELAY2 as CHR in UTM. ISP-A has the UDP 13233 port mapping ("open"), ISP-B and ISP-C don't.

**Survival criterion:** traffic between LAN A and LAN B resumes without a human within time T. The
hosts' addresses don't change, only the path, so TCP sessions between PCs normally survive: packets
lost during the switch are retransmitted.

**Method:** a continuous ping between two sites' LAN addresses (`10.10.N.1`, every 0.5 s), started
from the router itself over the API. The event is triggered during the ping, and the outage is the
longest run of lost packets. Active routes are polled every 1–2 s. For scenario 10, where the sites
can't be reached, ping scripts on the routers wrote their results to the RouterOS log.

| # | Scenario | How it was triggered | Result |
|---|---|---|---|
| 1 | Normal operation | 3 min of pings on A–B (direct) and B–C (relay) | 720 packets, **0 lost** |
| 2 | NAT allows a direct link | A has a port mapping | A–B and A–C **direct** (`wg-p2p`, distance 1) |
| 3 | Both sides closed | B and C have no mapping | B–C **via RELAY1**, RELAY2 as backup |
| 4 | Direct link breaks | INET drops all UDP 13233 | Switched to RELAY1 after 25 s; **outage 28.5 s**. Back to direct ~5 s after unblocking, 0 lost |
| 5 | Main relay fails | `wg0` disabled on RELAY1 | Switched to RELAY2; **outage 23.5 s**. Controller reached every site via RELAY2. Back to RELAY1 in ~6 s, 0 lost |
| 6 | Relay gets slow | dummynet +40 ms (section 11) | Not re-run (needs `sudo`); delay confirmed manually on 2026-11-29 |
| 7 | Site's public IP changes | ISP-A NAT moved .11 → .21, its conntrack cleared | Relays learned the new address in 4 s; **relay path lost 3 s** (5.5 s when moving back) |
| 8 | Controller does nothing | No controller action during scenarios 4, 5, 9 and 10 (job list empty) | Every switch was made by the routers (`check-gateway`) |
| 9 | Site router reboots | `/system reboot` on hEX-C | Traffic back after **39.5 s**; direct A–C link restored by itself at 46.6 s |
| 10 | Both relays down for 60 s | `wg0` disabled on both relays | A–B (direct) **0 of 100 probes lost**. B–C down ~66 s (60 s + recovery). Sites unmanageable meanwhile; controller reached all 5 s after the relays returned |
| 11 | Site loses internet | — | Out of scope (needs a second WAN) |
| 12 | Manual config change | On hEX-B: one route's distance 2 → 9, another route disabled | Distance repaired by `apply`. The disabled route was **not** repaired: fixed in `ensure()`, re-tested, then the second `apply` reported 0 changes |

## Findings

- **Fixed: `apply` did not re-enable items disabled by hand.** RouterOS reports `disabled` only when it
  is true, and `ensure()` never compared it. `ensure()` now re-enables any netctl item found disabled.
- **RouterOS 7.25 conntrack fields:** `src-address` / `dst-address` no longer contain the port (it's
  in `src-port` / `dst-port`). That's why `dst-address~":13233"` matched nothing. Use
  `[find where protocol=udp]`, or match on `dst-port`.
- **Scenario 7, direct link:** unaffected in the lab only because INET's port mapping stayed on the old
  address. In real life the port forward moves with the new IP, and the other sites' `wg-p2p` peers
  keep the old endpoint until the next `apply` (the controller's periodic `optimize`, every 60 s by default, does that).
- **Typical failover is 23–29 s:** that is the `check-gateway=ping` detection time. It can be shortened
  with BFD, or with a netwatch script and shorter intervals.
- **The routers' clocks aren't synced** (their logs show 2026-11-28). Enable `/system ntp client` for
  readable logs.
