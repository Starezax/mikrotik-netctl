# 2026-11-29 13:15:16 by RouterOS 7.19.4
# system id = QhdpQXogb5G
#
#
#
/interface wireguard
add comment=netctl listen-port=51820 mtu=1420 name=wg0
/port
set 0 name=serial0
/interface wireguard peers
add allowed-address=10.101.0.11/32,10.10.1.0/24 comment=netctl interface=wg0 \
    name=peer1 public-key="w1ecFC4uIhhzruB8TV3+Q0ydFQ2EuCijirNipnVFMWY="
add allowed-address=10.101.0.12/32,10.10.2.0/24 comment=netctl interface=wg0 \
    name=peer2 public-key="bK0YVRjyXDoRjSyyIz62HoE8LeoS1opH38lQidJQHhU="
add allowed-address=10.101.0.13/32,10.10.3.0/24 comment=netctl interface=wg0 \
    name=peer3 public-key="ypk+Di4mFVPj2hcYZuLoJkeDMYYnunaUzr6bK35ov3s="
/ip address
add address=10.101.0.1/24 comment=netctl interface=wg0 network=10.101.0.0
add address=172.16.100.101/24 interface=ether1 network=172.16.100.0
/ip firewall nat
add action=masquerade chain=srcnat comment=mgmt out-interface=wg0 \
    src-address=172.16.100.1
/ip route
add dst-address=0.0.0.0/0 gateway=172.16.100.1
add comment=netctl dst-address=10.10.1.0/24 gateway=10.101.0.11
add comment=netctl dst-address=10.10.2.0/24 gateway=10.101.0.12
add comment=netctl dst-address=10.10.3.0/24 gateway=10.101.0.13
/ip service
set api address=172.16.100.1/32
/system identity
set name=RELAY1
#error exporting "/system/routerboard/mode-button"
#error exporting "/system/routerboard/reset-button"
#error exporting "/system/routerboard/wps-button"
