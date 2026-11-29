# 2026-11-29 13:15:23 by RouterOS 7.19.4
# system id = 8Oy/3zvBTmO
#
#
#
/interface wireguard
add comment=netctl listen-port=51820 mtu=1420 name=wg0
/port
set 0 name=serial0
/ip settings
set max-neighbor-entries=8192
/ipv6 settings
set max-neighbor-entries=4096 min-neighbor-entries=1024 \
    soft-max-neighbor-entries=2048
/interface wireguard peers
add allowed-address=10.102.0.11/32,10.10.1.0/24 comment=netctl interface=wg0 \
    name=peer1 public-key="sM7v06fSPBdtuYIOgw5t6LHjSrj2De1jVHWMJja63Hg="
add allowed-address=10.102.0.12/32,10.10.2.0/24 comment=netctl interface=wg0 \
    name=peer2 public-key="AliqbAquetJIELFxWiiP8tVKMK3zECzKIPmtv8a7vko="
add allowed-address=10.102.0.13/32,10.10.3.0/24 comment=netctl interface=wg0 \
    name=peer3 public-key="+CgAL+PDA2Ax2ukfwk/3kgSLiVWHaAQek1qaB+c5LTk="
/ip address
add address=10.102.0.1/24 comment=netctl interface=wg0 network=10.102.0.0
add address=172.16.100.102/24 interface=ether1 network=172.16.100.0
/ip firewall nat
add action=masquerade chain=srcnat comment=mgmt out-interface=wg0 \
    src-address=172.16.100.1
/ip route
add dst-address=0.0.0.0/0 gateway=172.16.100.1
add comment=netctl dst-address=10.10.1.0/24 gateway=10.102.0.11
add comment=netctl dst-address=10.10.2.0/24 gateway=10.102.0.12
add comment=netctl dst-address=10.10.3.0/24 gateway=10.102.0.13
/ip service
set api address=172.16.100.1/32
/system identity
set name=RELAY2
#error exporting "/system/routerboard/mode-button"
#error exporting "/system/routerboard/reset-button"
#error exporting "/system/routerboard/wps-button"
