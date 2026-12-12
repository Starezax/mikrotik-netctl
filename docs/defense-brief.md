# Defense brief: context for the final presentation

The presentation should answer two things:
1. **Why this is needed:** the real-world problem.
2. **What we did and how it works:** a high-level overview, not implementation details.

Everything below is source material for that. The slides are for the professor and the mentor (in
Ukrainian). Every number was measured on our hardware; don't round it up.

Team: Арсен Боцко, Іван Зарицький, Нестор Лейко. Mentor: Максим Білик. UCU, Computer Networks.

---

## Why this is needed

An organisation with several locations (offices, shops, campuses, remote sites with sensors or
cameras) wants their local networks to work as one private network. In practice:

- **Every location is behind its provider's NAT.** It can open connections out, but nobody can
  connect *to* it. Often there's no public IP, and nobody at the site to set up port forwarding.
- **The traffic crosses the public internet,** so it must be encrypted.
- **Things fail:** a server goes down, a provider changes the site's IP, a router reboots. The
  network has to find another path on its own, without an administrator.
- **Manual setup doesn't scale.** Adding one site means configuring keys, addresses and routes on
  that router *and on every other router*. That's slow, error-prone, and grows with every site.

Commercial products solve this (SD-WAN, Tailscale, ZeroTier). We built the same idea ourselves on
inexpensive MikroTik hEX routers.

## What we built, in one sentence

Every site router **dials out** encrypted WireGuard tunnels to two relay servers with public
addresses, connects **directly** to other sites wherever NAT allows, and a **controller** keeps the
desired state of the whole network in one file and makes every router match it automatically.

## How it works (high level)

```
          RELAY 1 (public IP)          RELAY 2 (public IP)          CONTROLLER
              ▲     ▲     ▲              ▲     ▲     ▲          desired state + web UI
              │     │     │              │     │     │
         provider NAT  provider NAT  provider NAT
              │     │     │
           Site A ═════ Site B     Site C        ═ direct tunnel where NAT allows
              ║                      ║
              ╚══════════════════════╝
```

**Connecting through NAT.** A router behind NAT can always open outgoing connections. So each site
connects out to both relays and keeps those tunnels alive. No public IP or port forwarding is needed at
the site.

**Encryption.** All traffic between sites goes through WireGuard tunnels. Each router generates its
own keys, and its private key never leaves it. Normal internet traffic still goes out locally; only
traffic between sites uses the tunnels.

**Direct connections.** Where at least one side of a pair allows incoming traffic, the two sites talk
directly, which is faster and doesn't depend on the relays. Otherwise the pair goes through a relay.

**Automatic failover.** Each router holds several routes to every other site, in order of preference:
direct, then the better relay, then the other relay. It checks each path constantly and switches by
itself when one fails. The controller isn't involved, so the network keeps working even if the
controller is down.

**Choosing the fastest relay.** The controller measures delays from every site to every relay and
picks the best relay for each pair of sites. It only switches when the improvement is clear, so routes
don't flap. This runs every minute and whenever a site joins or leaves.

**One source of truth.** The whole network is described in one file: relays, sites, their networks.
The controller compares each router with it and adds, fixes or removes what differs. If someone changes
a router by hand, the controller repairs it within a minute.

**Adding a new location (provisioning).** The router "calls home" to our controller; it does **not**
use DHCP:
1. The administrator creates a one-time invite code in the web UI.
2. At the new location, someone plugs a laptop into the factory-new router and runs one command with
   that code.
3. The router generates its keys, registers with the controller, and receives its configuration.
4. The controller then updates every other router.

DHCP-based provisioning would require controlling the DHCP server at each location. We don't, because
the routers sit behind other people's providers. Today this is "low-touch" (one command). "Zero-touch"
is the same mechanism with the registration preloaded on the router.

**Web interface.** It shows:
- the live topology: which pairs are direct, which go through which relay, what is unreachable;
- each router's tunnels and routes;
- the delay table.

From it the administrator can apply and optimize, create invites and remove sites. A token protects
it; the person installing a router only ever gets an invite code.

## What we achieved

- **Working on real hardware:** 4 × MikroTik hEX S and a MacBook.
  - One hEX acts as "the internet + three providers" with NAT.
  - Three hEXes are the sites.
  - The laptop runs the two relays (virtual MikroTik routers), the controller and the web UI.
- **Every requirement of the assignment is covered:** secure, distributed, fault-tolerant, centrally
  managed, optimized routing (direct where possible, otherwise the fastest relay), automated
  provisioning, a UI.
- **Failure scenarios measured on the hardware.** "Survives" means traffic resumes with no human
  involved. Host addresses don't change, so connections between computers normally survive the switch.

| Scenario | Result |
|---|---|
| Normal operation, 3 minutes | 0 packets lost |
| Direct link breaks | Moves to a relay in **28.5 s** |
| Main relay fails | Moves to the backup relay in **23.5 s** |
| Site's public IP changes | **3 s** of loss |
| Site router reboots | Back in **39.5 s**, direct links restored by themselves |
| Both relays down for 60 s | Direct pairs unaffected; relay-only pairs down for the duration |
| Someone changes a router by hand | Repaired automatically within a minute |
| Controller down | Routing and failover keep working; only changes are paused |

The 20–30 s comes from how often routers check their paths. It can be made faster (future work).

## Limitations and next steps (one closing slide)

- **Faster failover:** shorter path checks, or BFD.
- **Relays on real cloud servers** in different countries, so "fastest relay" reflects real geography.
- **Zero-touch provisioning:** the router registers itself on first boot.
- **Production hardening:** encrypted management connections (HTTPS, API over TLS), strong
  passwords.
- **Two closed NATs can't connect directly** without a port forward. Such pairs always use a relay,
  by design.
