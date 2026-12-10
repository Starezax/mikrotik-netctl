# Hardware lab: 4 × MikroTik hEX S + a MacBook

How to run the project on real devices instead of GNS3. Branch: `hardware`.

Only the infrastructure is configured by hand: the "internet" box and the two relays.
The three site routers start in their factory state and join the network with `provision.py`.
The controller then configures them, the relays and every other site.

| GNS3 lab | Hardware lab |
|---|---|
| INTERNET switch + ISP-A/B/C/D (5 nodes) | one hEX S, called **INET**: internet segment on ether1, ISP-A/B/C on ether2–4 |
| RELAY1, RELAY2 (CHR) on the INTERNET switch | two CHR VMs in **UTM** on a Host Only network 172.16.100.0/24; the **Mac routes** it to INET |
| CONTROLLER (Alpine) | the **Mac** itself, 203.0.113.200 on the USB adapter |
| hEX-A..C built by hand, hEX-D provisioned | **hEX-A, B and C all provisioned** with `provision.py` |
| PC-D in the new router's LAN | the Mac reaches the new router through INET **ether5** (the provisioning port) |
| site LAN on `ether2` | site LAN on `bridge` (ether2–5), RouterOS default config kept |
| no firewall on CHR | hEX default firewall; `provision.py` and `netctl.py` add the tunnels to the `LAN` list |

## 0. What you need

- 4 × hEX S (RouterOS 7.x; these units run 7.25.2)
- a MacBook with one USB-C Ethernet adapter (here: AX88179A, interface `en9`)
- 5 patch cables
- UTM (free): https://mac.getutm.app
- the CHR **ARM64 raw disk image**, same version as the hEX: https://mikrotik.com/download, section Cloud Hosted Router
- the sticker password of each hEX

## 1. Topology and cables

```
   MacBook (IP forwarding on = the router in front of the relays)
   ├─ Wi-Fi: your normal internet (untouched)
   ├─ bridge100 (UTM Host Only) 172.16.100.1
   │    ├─ UTM VM RELAY1 172.16.100.101
   │    └─ UTM VM RELAY2 172.16.100.102
   └─ en9 (USB Ethernet) 203.0.113.200  = controller
        │
      ether1
   ┌─────────────────────────── INET (hEX S) ───────────────────────────┐
   │ ether1 203.0.113.11/.12/.13 = public addresses of ISP-A/B/C          │
   │ ether2 100.64.1.1 (ISP-A)  ether3 100.64.2.1 (ISP-B)  ether4 100.64.3.1 (ISP-C) │
   │ ether5 192.168.88.2 = provisioning port                              │
   └──ether2──────────────ether3──────────────ether4──────────ether5─────┘
        │                    │                    │               │
      ether1               ether1               ether1         ether2 of the router
      hEX-A                hEX-B                hEX-C          being provisioned
      10.10.1.0/24         10.10.2.0/24         10.10.3.0/24
```

| Cable | From | To |
|---|---|---|
| 1 | Mac USB adapter | INET ether1 |
| 2 | INET ether2 | hEX-A ether1 |
| 3 | INET ether3 | hEX-B ether1 |
| 4 | INET ether4 | hEX-C ether1 |
| 5 | INET ether5 | ether2 of the router being provisioned (moved from router to router) |

## 2. Addressing

| What | Value |
|---|---|
| Internet segment | 203.0.113.0/24: Mac .200, INET .11/.12/.13 |
| Relay network (UTM Host Only, behind the Mac) | 172.16.100.0/24: Mac .1, RELAY1 .101, RELAY2 .102 |
| Provider networks | 100.64.N.0/24, ISP = .1, hEX = .2 (DHCP, single-address pool) |
| Provisioning port | 192.168.88.0/24: INET ether5 = .2, the new hEX = .1 (factory) |
| Site LANs | 10.10.N.0/24, router .1 (N = 1, 2, 3 for A, B, C) |
| Tunnels via RELAY1 / RELAY2 | 10.101.0.0/24 / 10.102.0.0/24, relay .1, site = id (11, 12, 13) |
| Direct P2P tunnels | 10.100.0.0/24, site = id, `wg-p2p`, UDP 13233 |
| "Open" NAT (port mapping) | ISP-A, ISP-B. "Closed": ISP-C |
| API account | user `controller`, password `admin` (lab only) |

## 3. The Mac

### 3.1 Adapter address
System Settings → Network → AX88179A (USB Ethernet) → Details → TCP/IP:
- Configure IPv4: **Manually**
- IP address: `203.0.113.200`
- Subnet mask: `255.255.255.0`
- Router: **empty** (internet stays on Wi-Fi)

Check:
```
ifconfig en9 | grep "inet "
```
Expected: `inet 203.0.113.200 netmask 0xffffff00 ...`

### 3.2 Python
In the repository:
```
git checkout hardware
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
python3 -c "import librouteros, yaml; print('ok')"
```
Run `source .venv/bin/activate` again in every new terminal.

### 3.3 Forwarding and routes (after INET and the relays are up)
The Mac is the router between the relay network (bridge100) and the internet segment (en9):
```
sudo sysctl -w net.inet.ip.forwarding=1
sudo route -n add -net 10.101.0.0/24 172.16.100.101
sudo route -n add -net 10.102.0.0/24 172.16.100.102
sudo route -n add -net 192.168.88.0/24 203.0.113.11
```
All four are lost on reboot; the routes also disappear when the adapter is unplugged, the Mac sleeps,
or the relay VMs are stopped (bridge100 goes away). If the controller suddenly can't reach anything,
run them again. Check with `sysctl net.inet.ip.forwarding` and `netstat -rn | grep -E "10.10|192.168.88"`.

## 4. INET (hEX #1: internet + ISP-A/B/C)

### 4.1 Reset without the default config
Connect the Mac to the hEX (any port), log in with WinBox or SSH, and run:
```
/system reset-configuration no-defaults=yes skip-backup=yes
```
After the reset the router has no IPv4 address. Reach it over its IPv6 link-local address. It is
shown in WinBox → Neighbors; `%en9` is the Mac's adapter:
```
ssh admin@fe80::3a32:7aff:fe44:74e5%en9
```
(If WinBox "Connect" by MAC address times out: System Settings → Privacy & Security → Local Network →
allow WinBox, or just use the SSH line above.)

Now move the Mac's cable to **INET ether1**.

### 4.2 Configuration
SSH paste of several lines works on real hardware; the line-by-line rule was a GNS3 console issue.
```
/system identity set name=INET
/ip address add address=203.0.113.11/24 interface=ether1
/ip address add address=203.0.113.12/24 interface=ether1
/ip address add address=203.0.113.13/24 interface=ether1
/ip address add address=100.64.1.1/24 interface=ether2
/ip address add address=100.64.2.1/24 interface=ether3
/ip address add address=100.64.3.1/24 interface=ether4
/ip address add address=192.168.88.2/24 interface=ether5
```
NAT of each provider: everything leaving the provider network gets that provider's public address
(also traffic to another provider, so site ↔ site P2P really crosses two NATs):
```
/ip firewall nat add chain=srcnat src-address=100.64.1.0/24 out-interface=!ether2 action=src-nat to-addresses=203.0.113.11 comment=ISP-A
/ip firewall nat add chain=srcnat src-address=100.64.2.0/24 out-interface=!ether3 action=src-nat to-addresses=203.0.113.12 comment=ISP-B
/ip firewall nat add chain=srcnat src-address=100.64.3.0/24 out-interface=!ether4 action=src-nat to-addresses=203.0.113.13 comment=ISP-C
```
DHCP for the sites' WAN (a factory hEX has a DHCP client on ether1). One address per pool, so each
site always gets .2:
```
/ip pool add name=isp-a ranges=100.64.1.2
/ip pool add name=isp-b ranges=100.64.2.2
/ip pool add name=isp-c ranges=100.64.3.2
/ip dhcp-server add name=isp-a interface=ether2 address-pool=isp-a disabled=no
/ip dhcp-server add name=isp-b interface=ether3 address-pool=isp-b disabled=no
/ip dhcp-server add name=isp-c interface=ether4 address-pool=isp-c disabled=no
/ip dhcp-server network add address=100.64.1.0/24 gateway=100.64.1.1
/ip dhcp-server network add address=100.64.2.0/24 gateway=100.64.2.1
/ip dhcp-server network add address=100.64.3.0/24 gateway=100.64.3.1
```
"Open" providers ISP-A and ISP-B: UDP 13233 is mapped to their router (what UPnP/NAT-PMP does at home).
ISP-C stays "closed":
```
/ip firewall nat add chain=dstnat dst-address=203.0.113.11 protocol=udp dst-port=13233 action=dst-nat to-addresses=100.64.1.2 comment="p2p port mapping"
/ip firewall nat add chain=dstnat dst-address=203.0.113.12 protocol=udp dst-port=13233 action=dst-nat to-addresses=100.64.2.2 comment="p2p port mapping"
```
Provisioning port: the Mac reaches a new router's factory address 192.168.88.1 through ether5.
Masquerade makes the request come from 192.168.88.2, which the hEX default firewall accepts as LAN:
```
/ip firewall nat add chain=srcnat out-interface=ether5 action=masquerade comment=provisioning
```
The relays live behind the Mac:
```
/ip route add dst-address=172.16.100.0/24 gateway=203.0.113.200
```

### 4.3 Check
```
/ip address print
/ip firewall nat print
```
Expected: 7 addresses; 6 NAT rules (3 src-nat ISP-A/B/C, 2 dst-nat port mapping, 1 provisioning).
From the Mac, `ping -c 3 203.0.113.11` works, and after it `ssh admin@203.0.113.11` replaces link-local.

## 5. Relays: CHR in UTM

### 5.1 Why UTM with the hypervisor off
On macOS 26.6.2 ARM guests that use Apple's hypervisor get stuck in a reset loop (UTM issue #7841).
VMware Fusion always uses the hypervisor, so CHR loops there too. In UTM the hypervisor can be turned off
(QEMU emulates the CPU). It is slower, which doesn't matter for a relay.

Why Host Only and not Bridged: with **Bridged** mode on the AX88179A USB adapter, the VM's frames never
reached the cable (ARP `failed` on the relay, `incomplete` on the Mac), while **Shared** mode worked.
Some USB adapters (and Wi-Fi) can't bridge. So the relays get their own network inside the Mac, and the Mac
routes it, like a data-centre router in front of the relay servers. Side benefit: all relay traffic
crosses the Mac, which is where delay can be added for the optimization demo (section 11).

### 5.2 Disk images
Unzip the CHR ARM64 image and make one copy per relay (never clone one VM into the other: same MAC,
same keys):
```
cp chr-7.25.2-arm64.img relay1.img
cp chr-7.25.2-arm64.img relay2.img
```

### 5.3 Create the VM (RELAY1)
UTM → **+** → **Virtualize** → **Linux**:
- "Use Apple Virtualization": **unchecked**
- Boot ISO: skip
- Memory 512 MB, CPU cores 1
- Storage: anything (deleted below)
- Name `RELAY1`, tick **Open VM Settings**

Settings:

| Section | Setting |
|---|---|
| QEMU | **Use Hypervisor: off**, UEFI Boot: on, RNG Device: off |
| System | Architecture ARM64, System `virt`, CPU **cortex-a72** (if it doesn't boot: `cortex-a710`) |
| Drives | delete the default drive; **New → Import** `relay1.img`, interface **VirtIO** |
| Display | delete; add **Serial**, mode Built-in Terminal |
| Network | **Host Only**, card `virtio-net-pci`; Show Advanced Settings → Guest Network `172.16.100.0/24` (same on both VMs) |

The Guest Network must be a private (RFC 1918) range. With `198.51.100.0/24` the VM refused to start:
`cannot create vmnet interface: general failure (possibly not enough privileges)`. Don't use 10.x
(the sites route all of 10.0.0.0/8 into the tunnels) or 192.168.88.x (provisioning).

Start it. After 30–90 s the serial window shows `MikroTik Login:`. Log in as `admin` with an empty password,
answer `n` to the license question, and set a new password. `flash.ko` / `bad image` messages from the ARM64 image are
harmless as long as you reach the login prompt.

If it still reboots in a loop: the x86 image, fully emulated. **Emulate** → **Other** → x86_64, Standard PC
(Q35), 512 MB, QEMU → UEFI Boot **off**, import `chr-7.25.2.img` (x86 raw image) as VirtIO, same network.

### 5.4 RELAY1 configuration
Serial console, or SSH from the Mac once the address is set (`ssh admin@172.16.100.101`):
```
/system identity set name=RELAY1
/ip dhcp-client remove [find]
/ip address add address=172.16.100.101/24 interface=ether1
/ip route add dst-address=0.0.0.0/0 gateway=172.16.100.1
/interface wireguard add name=wg0 listen-port=51820
/ip firewall nat add chain=srcnat src-address=172.16.100.1 out-interface=wg0 action=masquerade comment=mgmt
/user add name=controller group=full password="admin"
/ip service set api address=172.16.100.1/32 disabled=no
```
- `wg0` is created here only so the NAT rule has an interface; `netctl.py apply` adopts it and adds its address.
- The controller talks to the relays from the Mac's address on the relay network, **172.16.100.1**
  (not 203.0.113.200), so the `mgmt` NAT rule and the API allow-list use that address.

### 5.5 RELAY2
Repeat 5.3 with `relay2.img` and name `RELAY2`, then:
```
/system identity set name=RELAY2
/ip dhcp-client remove [find]
/ip address add address=172.16.100.102/24 interface=ether1
/ip route add dst-address=0.0.0.0/0 gateway=172.16.100.1
/interface wireguard add name=wg0 listen-port=51820
/ip firewall nat add chain=srcnat src-address=172.16.100.1 out-interface=wg0 action=masquerade comment=mgmt
/user add name=controller group=full password="admin"
/ip service set api address=172.16.100.1/32 disabled=no
```

### 5.6 Check
Mac (`bridge100` appears once a Host Only VM is running):
```
ifconfig | grep -B4 "172.16.100"
ping -c 3 172.16.100.101
ping -c 3 172.16.100.102
python3 -c "from librouteros import connect; api=connect(host='172.16.100.101', username='controller', password='admin', port=8728); print(list(api.path('system','identity')))"
python3 -c "from librouteros import connect; api=connect(host='172.16.100.102', username='controller', password='admin', port=8728); print(list(api.path('system','identity')))"
```
Expected: `bridge100` with `inet 172.16.100.1`, ping replies, then `[{'name': 'RELAY1'}]` and `[{'name': 'RELAY2'}]`.

Now turn on forwarding and add the Mac routes from 3.3, then check the path INET ↔ relay through the Mac.
INET:
```
/ping 172.16.100.101 count=3
```
RELAY1 (and RELAY2):
```
/ping 203.0.113.11 count=3
```
Expected: replies with TTL 63 (one router in between: the Mac), a few ms.

## 6. Controller: first run

`network.yaml` on this branch has `sites: {}` and the invites `INVITE-A`, `INVITE-B`, `INVITE-C`.
```
python3 netctl.py apply
```
Expected: lines like `[RELAY1] ~ /interface/wireguard name=wg0 -> comment=netctl` (adopted) and
`[RELAY1] + /ip/address address=10.101.0.1/24 interface=wg0`, the same for RELAY2, then `Done: N change(s).`
A second `apply` must print `Done: everything already matches network.yaml.`

Start the enrollment service in a second terminal and leave it running:
```
source .venv/bin/activate
python3 enroll_server.py
```
Expected: `enroll server listening on :8080`. Check from the first terminal:
```
curl -s http://203.0.113.200:8080/relays
```
Expected: `{"relays": {"RELAY1": {"site_if": "wg-r1", "site_port": 13231}, "RELAY2": {...}}}`

## 7. Enroll the sites

Do it in the order A, B, C: the id (and so the LAN) follows the order, so hEX-A gets 10.10.1.0/24.

### 7.1 hEX-A
1. The router must be in its factory state (default config). If it has been used before:
   `/system reset-configuration skip-backup=yes` (keeps the default config).
2. Cables: hEX-A **ether1** → INET **ether2**; hEX-A **ether2** → INET **ether5**. Wait ~1 min for boot.
3. INET (forget the previous router behind ether5):
```
/ip arp remove [find where address=192.168.88.1]
```
4. Mac:
```
ping -c 3 192.168.88.1
python3 provision.py --password STICKER_PASSWORD --token INVITE-A --name hEX-A --lan-if bridge
```
Expected output of `provision.py`:
```
1/5 connecting to the router at 192.168.88.1
2/5 asking the controller which tunnels to create
3/5 creating WireGuard interfaces (keys are generated on the router)
4/5 registering with the controller
    accepted: hEX-A, LAN 10.10.1.0/24
5/5 applying the configuration
    controller account 'controller' ready
    ...
    API allowed only from 10.101.0.1/32,10.102.0.1/32,192.168.88.0/24
Done. hEX-A is registered:
```
Expected in the `enroll_server.py` terminal, within ~10–60 s:
```
[enroll] hEX-A: id 11, LAN 10.10.1.0/24
...
[hEX-A] connected via 10.101.0.11
...
[enroll] hEX-A is in the network
```
`waiting for hEX-A (attempt n/12)` a few times is normal while the tunnel comes up.

### 7.2 hEX-B
Same steps, with: hEX-B ether1 → INET **ether3**, hEX-B ether2 → INET ether5 (move the cable from hEX-A).
```
/ip arp remove [find where address=192.168.88.1]
```
```
python3 provision.py --password STICKER_PASSWORD --token INVITE-B --name hEX-B --lan-if bridge
```

### 7.3 hEX-C
hEX-C ether1 → INET **ether4**, hEX-C ether2 → INET ether5.
```
/ip arp remove [find where address=192.168.88.1]
```
```
python3 provision.py --password STICKER_PASSWORD --token INVITE-C --name hEX-C --lan-if bridge
```
Leave hEX-C on ether5 afterwards: it lets the Mac act as a PC behind hEX-C (section 8.3).

### 7.4 Save the state
`enroll_server.py` rewrote `network.yaml` (3 sites, no invites). Commit it:
```
git add network.yaml
git commit -m "hardware: hEX-A, hEX-B, hEX-C enrolled"
```

## 8. Check the network

### 8.1 Controller
```
python3 netctl.py status
python3 netctl.py apply
```
Expected: all three sites connected via 10.101.0.x, recent handshakes on wg-r1/wg-r2, and from `apply`:
```
P2P between sites:
  hEX-A <-> hEX-B: direct
  hEX-A <-> hEX-C: direct
  hEX-B <-> hEX-C: direct
Done: everything already matches network.yaml.
```
A–C and B–C are direct because one open side per pair is enough (WireGuard roams to the closed side's
real source port).

### 8.2 From the routers
Through any site's SSH: Mac → hEX-C via 192.168.88.1, or `ssh admin@10.101.0.11` for hEX-A (the
API/SSH path through RELAY1; `10.102.0.11` goes through RELAY2). On hEX-A:
```
/interface wireguard peers print detail
/ip route print where dst-address~"10.10."
/ping 10.10.2.1 src-address=10.10.1.1 count=3
/tool traceroute 10.10.2.1 src-address=10.10.1.1
```
Expected: the route to 10.10.2.0/24 via 10.100.0.12 (P2P) is active at distance 1, relays at 2 and 3;
the traceroute shows one hop (direct tunnel), no relay address.

On INET (the providers only see WireGuard UDP between public addresses):
```
/ip firewall connection print where protocol=udp
```

### 8.3 The Mac as a PC behind hEX-C (optional)
hEX-C is still on ether5, so INET ether5 can play PC-C (10.10.3.10) and hand the Mac's traffic
into hEX-C's LAN. The src-nat matters: replies must come back to an address in 10.10.3.0/24, which
the other sites route through their tunnels (not 192.168.88.x, which every hEX also has on its own LAN).
INET:
```
/ip address add address=10.10.3.10/24 interface=ether5
/ip route add dst-address=10.10.0.0/16 gateway=10.10.3.1 comment="mac as pc-c"
/ip firewall nat add chain=srcnat out-interface=ether5 dst-address=10.10.0.0/16 action=src-nat to-addresses=10.10.3.10 comment="mac as pc-c" place-before=[find where comment=provisioning]
```
Mac:
```
sudo route -n add -net 10.10.0.0/16 203.0.113.11
ping -c 3 10.10.1.1
traceroute 10.10.1.1
```
Expected: 203.0.113.11 (INET) → 10.10.3.1 (hEX-C) → 10.10.1.1 (hEX-A, over the direct tunnel, no relay hop).
Remove before provisioning another router on ether5:
`/ip firewall nat remove [find where comment="mac as pc-c"]`, `/ip route remove [find where comment="mac as pc-c"]`,
`/ip address remove [find where address="10.10.3.10/24"]`.

## 9. Fallback to the relay (both sides closed)

Make ISP-B "closed" as well. B ↔ C then has no open side. INET:
```
/ip firewall nat remove [find where comment="p2p port mapping" and dst-address=203.0.113.12]
/ip firewall connection remove [find where protocol=udp]
```
After ~3 min (the last handshake must be older than 180 s):
```
python3 netctl.py apply
```
Expected: `hEX-B <-> hEX-C: via relay (no handshake)`, the other two pairs still `direct`. On hEX-B,
`/tool traceroute 10.10.3.1 src-address=10.10.2.1` now shows the relay (10.101.0.1 or 10.102.0.1).

Restore:
```
/ip firewall nat add chain=dstnat dst-address=203.0.113.12 protocol=udp dst-port=13233 action=dst-nat to-addresses=100.64.2.2 comment="p2p port mapping"
/ip firewall connection remove [find where protocol=udp]
```

## 10. Relay failover

Your SSH sessions to the sites run **through a relay** too (Mac → relay → `wg-rN` → site). Disabling a relay
cuts every session that goes through it, so open the sessions through the relay you are **not** going to stop.

1. Which relay carries B ↔ C? On hEX-B:
```
/ip route print where dst-address=10.10.3.0/24
```
   The active route (`A` flag) has gateway `10.101.0.1` (RELAY1) or `10.102.0.1` (RELAY2).
2. Connect to hEX-B through the **other** relay (here: RELAY1 carries the pair, so via RELAY2):
```
ssh admin@10.102.0.12
```
   (hEX-C is also reachable without any relay via the provisioning port: `ssh admin@192.168.88.1`.)
3. Start the ping on hEX-B:
```
/ping 10.10.3.1 src-address=10.10.2.1 count=200
```
4. Stop the relay that carries the pair. Pause its VM in UTM, or on the relay (its serial console, or
   `ssh admin@172.16.100.101`: the relay's own address is not behind a tunnel):
```
/interface wireguard disable wg0
```
5. After 20–30 s, `check-gateway` marks the route inactive and the pings continue through the other relay
   (a few `timeout` lines in between). On hEX-B:
```
/ip route print where dst-address=10.10.3.0/24
```
6. The controller keeps working: `connect_all()` falls back to the second relay's tunnel addresses.
```
python3 netctl.py status
```
   Expected: `[hEX-B] connected via 10.102.0.12` etc.

Undo: resume the VM, or on the relay `/interface wireguard enable wg0`.

## 11. Route optimization

Both relays sit behind the same Mac, so their RTTs are almost equal and the hysteresis (switch only
if >20 % and >5 ms better) keeps the current choice. To get a difference, the Mac delays the UDP
going to one relay with dummynet. This is the equivalent of the GNS3 "Delay 40 ms" filter. Every site's
WireGuard packets to a relay pass through the Mac's `bridge100`.

1. Both relays must be up (undo section 10 first). Baseline:
```
python3 netctl.py optimize
python3 netctl.py status
```
   Note which relay the pairs use. `lab/hw-delay.pf` delays RELAY1 (`172.16.100.101`). If the pairs
   are on RELAY2, change the address in the file to `172.16.100.102`.
2. Add the delay (on the Mac):
```
sudo dnctl pipe 1 config delay 40
sudo pfctl -f lab/hw-delay.pf
sudo pfctl -E
```
   Check on hEX-B: `/ping 10.101.0.1 count=5` shows ~40 ms more than `/ping 10.102.0.1 count=5`.
3. Optimize:
```
python3 netctl.py optimize
python3 netctl.py status
```
   Expected: in `optimize`'s RTT table the delayed relay's column shows ~40 ms, and every pair says
   `-> RELAY2 (was RELAY1)` (or the other way round). P2P pairs still go direct; the relay is only
   their backup. On hEX-B, `/ip route print where dst-address=10.10.3.0/24` shows the
   new relay's route at distance 1.
4. Monitoring loop: `python3 netctl.py watch 30`. Remove the delay while it runs. The routes do **not** move
   back on their own, because the RTTs are equal again and the hysteresis keeps the current choice.
5. Undo:
```
sudo pfctl -f /etc/pf.conf
sudo dnctl -q flush
```

## 12. Troubleshooting

| Symptom | Cause / fix |
|---|---|
| WinBox: `MacConnection syn timeout` | macOS blocks WinBox: Privacy & Security → Local Network. Or `ssh admin@fe80::…%en9` |
| CHR reboots in a loop | Hypervisor is on. UTM → QEMU → Use Hypervisor off; or the x86 image (5.3) |
| VM won't start: `cannot create vmnet interface: general failure` | Guest Network is not a private range; use 172.16.100.0/24 |
| Relay ARP `failed`, Mac ARP `(incomplete)` | Bridged mode over a USB adapter: use Host Only (5.3) |
| Relay pingable from the Mac, not from INET | forwarding off (`sysctl net.inet.ip.forwarding` must be 1); INET route to 172.16.100.0/24 missing; relay default route missing |
| `provision.py`: `cannot log into the router` | Mac route to 192.168.88.0/24 missing (3.3); cable not in the new hEX's **ether2** + INET ether5; stale ARP on INET (7.1 step 3); wrong sticker password |
| `provision.py`: `cannot reach controller` | `enroll_server.py` not running |
| `controller refused: 403` | invite already used; add a new one under `invites:` in `network.yaml` |
| enroll server stuck on `waiting for hEX-X` | on the hEX: `/interface wireguard peers print detail` (handshake?) and `/interface list member print` (wg-r1, wg-r2 in LAN?); relay `mgmt` NAT rule present; Mac routes (3.3) |
| Everything stopped after the Mac slept or a reboot | macOS dropped the routes / forwarding; run 3.3 again |
| P2P pair "via relay" although one side is open | stale conntrack on INET: `/ip firewall connection remove [find where protocol=udp]`, then `apply` |
| `ssh`: host key changed for 192.168.88.1 | different hEX behind the same address: `ssh-keygen -R 192.168.88.1` |

## 13. Starting over

1. Controller: `git checkout network.yaml` (back to no sites + 3 invites), then `python3 netctl.py apply`.
   It removes the sites' peers and routes from the relays (only items marked `netctl`).
2. Each site: `/system reset-configuration skip-backup=yes`.
3. Enroll again (section 7).

## 14. Saving

- Export every router (`/export file=hw-INET`, `hw-RELAY1`, `hw-hEX-A`, ...) and copy them off with
  `scp admin@203.0.113.11:hw-INET.rsc .` if you want them in the report.
- Commit `network.yaml` after any enrollment.
