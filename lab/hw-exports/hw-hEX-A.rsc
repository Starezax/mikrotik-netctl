# 2026-11-28 16:07:02 by RouterOS 7.25.2
# software id = 1PSJ-IXJ5
#
# model = E60iUGS
# serial number = HMN0B5ZCZ9V
/interface list
add comment=defconf name=WAN
add comment=defconf name=LAN
/ip neighbor discovery-settings
set discover-interface-list=LAN
/ip dhcp-server network
add address=192.168.88.0/24 comment=defconf dns-server=192.168.88.1 gateway=\
    192.168.88.1
/ip dns static
add address=192.168.88.1 comment=defconf name=router.lan type=A
/ip pool
add name=default-dhcp ranges=192.168.88.10-192.168.88.254
/ip ssh
set host-key-type=rsa known-hosts-validation=no
/ip service
set api available-from=10.101.0.1/32,10.102.0.1/32,192.168.88.0/24
/ipv6 firewall address-list
add address=::/128 comment="defconf: unspecified address" list=bad_ipv6
add address=::1/128 comment="defconf: lo" list=bad_ipv6
add address=fec0::/10 comment="defconf: site-local" list=bad_ipv6
add address=::ffff:0.0.0.0/96 comment="defconf: ipv4-mapped" list=bad_ipv6
add address=::/96 comment="defconf: ipv4 compat" list=bad_ipv6
add address=100::/64 comment="defconf: discard only " list=bad_ipv6
add address=2001:db8::/32 comment="defconf: documentation" list=bad_ipv6
add address=2001:10::/28 comment="defconf: ORCHID" list=bad_ipv6
add address=3ffe::/16 comment="defconf: 6bone" list=bad_ipv6
/interface bridge
add admin-mac=D0:EA:11:D4:E0:3C auto-mac=no comment=defconf name=bridge
/interface wireguard
add comment=netctl listen-port=13233 mtu=1420 name=wg-p2p
add comment=netctl listen-port=13231 mtu=1420 name=wg-r1
add comment=netctl listen-port=13232 mtu=1420 name=wg-r2
/disk settings
set auto-media-interface=bridge auto-media-sharing=yes auto-smb-sharing=yes
/interface list member
add comment=defconf interface=bridge list=LAN
add comment=defconf interface=ether1 list=WAN
add comment=netctl interface=wg-r1 list=LAN
add comment=netctl interface=wg-r2 list=LAN
add comment=netctl interface=wg-p2p list=LAN
/interface wireguard peers
add allowed-address=10.0.0.0/8 !client-listen-port comment=netctl \
    endpoint-address=172.16.100.101 endpoint-port=51820 interface=wg-r1 name=\
    peer1 persistent-keepalive=25s public-key=\
    "pCcLfLAWA3fYWzOf0rcrWl0y7GAB7EPy+NlnDIfiKj0="
add allowed-address=10.0.0.0/8 !client-listen-port comment=netctl \
    endpoint-address=172.16.100.102 endpoint-port=51820 interface=wg-r2 name=\
    peer2 persistent-keepalive=25s public-key=\
    "ToXyYKJvqLsHnGKzFesMxP3od/W02th88FUMGMlsIxw="
add allowed-address=10.100.0.12/32,10.10.2.0/24 !client-listen-port comment=\
    netctl endpoint-address=203.0.113.12 endpoint-port=13233 interface=wg-p2p \
    name=peer3 persistent-keepalive=10s public-key=\
    "ks8EF/5/qBiJ64O3ZiISdKa9mkHmLETGGrGRNh6PEEI="
add allowed-address=10.100.0.13/32,10.10.3.0/24 !client-listen-port comment=\
    netctl endpoint-address=203.0.113.13 endpoint-port=13233 interface=wg-p2p \
    name=peer4 persistent-keepalive=10s public-key=\
    "kCAb+c6z/ezpXuqZjsjWqSgAxe/qY8nv7TK0kH7Fjkc="
/ip address
add address=192.168.88.1/24 comment=defconf interface=bridge network=\
    192.168.88.0
add address=10.101.0.11/24 comment=netctl interface=wg-r1 network=10.101.0.0
add address=10.102.0.11/24 comment=netctl interface=wg-r2 network=10.102.0.0
add address=10.10.1.1/24 comment=netctl interface=bridge network=10.10.1.0
add address=10.100.0.11/24 comment=netctl interface=wg-p2p network=10.100.0.0
/ip dhcp-client
add comment=defconf interface=ether1 name=client1
/ip dhcp-server
add address-pool=default-dhcp interface=bridge name=defconf
/ip dns
set allow-remote-requests=yes
/ip firewall filter
add action=accept chain=input comment=\
    "defconf: accept established,related,untracked" connection-state=\
    established,related,untracked
add action=drop chain=input comment="defconf: drop invalid" connection-state=\
    invalid
add action=accept chain=input comment="defconf: accept ICMP" protocol=icmp
add action=accept chain=input comment=\
    "defconf: accept to local loopback (for CAPsMAN)" dst-address=127.0.0.1
add action=accept chain=input comment=netctl dst-port=13233 protocol=udp
add action=drop chain=input comment="defconf: drop all not coming from LAN" \
    in-interface-list=!LAN
add action=accept chain=forward comment="defconf: accept in ipsec policy" \
    ipsec-policy=in,ipsec
add action=accept chain=forward comment="defconf: accept out ipsec policy" \
    ipsec-policy=out,ipsec
add action=fasttrack-connection chain=forward comment="defconf: fasttrack" \
    connection-state=established,related
add action=accept chain=forward comment=\
    "defconf: accept established,related, untracked" connection-state=\
    established,related,untracked
add action=drop chain=forward comment="defconf: drop invalid" \
    connection-state=invalid
add action=drop chain=forward comment=\
    "defconf: drop all from WAN not DSTNATed" connection-nat-state=!dstnat \
    connection-state=new in-interface-list=WAN
/ip firewall nat
add action=masquerade chain=srcnat comment="defconf: masquerade" \
    ipsec-policy=out,none out-interface-list=WAN
/ip route
add check-gateway=ping comment=netctl distance=1 dst-address=10.10.2.0/24 \
    gateway=10.100.0.12
add check-gateway=ping comment=netctl distance=2 dst-address=10.10.2.0/24 \
    gateway=10.101.0.1
add check-gateway=ping comment=netctl distance=3 dst-address=10.10.2.0/24 \
    gateway=10.102.0.1
add check-gateway=ping comment=netctl distance=1 dst-address=10.10.3.0/24 \
    gateway=10.100.0.13
add check-gateway=ping comment=netctl distance=2 dst-address=10.10.3.0/24 \
    gateway=10.101.0.1
add check-gateway=ping comment=netctl distance=3 dst-address=10.10.3.0/24 \
    gateway=10.102.0.1
/ipv6 firewall filter
add action=accept chain=input comment=\
    "defconf: accept established,related,untracked" connection-state=\
    established,related,untracked
add action=drop chain=input comment="defconf: drop invalid" connection-state=\
    invalid
add action=accept chain=input comment="defconf: accept ICMPv6" protocol=\
    icmpv6
add action=accept chain=input comment="defconf: accept UDP traceroute" \
    dst-port=33434-33534 protocol=udp
add action=accept chain=input comment=\
    "defconf: accept DHCPv6-Client prefix delegation." dst-port=546 protocol=\
    udp src-address=fe80::/10
add action=accept chain=input comment="defconf: accept IKE" dst-port=500,4500 \
    protocol=udp
add action=accept chain=input comment="defconf: accept ipsec AH" protocol=\
    ipsec-ah
add action=accept chain=input comment="defconf: accept ipsec ESP" protocol=\
    ipsec-esp
add action=accept chain=input comment=\
    "defconf: accept all that matches ipsec policy" ipsec-policy=in,ipsec
add action=drop chain=input comment=\
    "defconf: drop everything else not coming from LAN" in-interface-list=\
    !LAN
add action=fasttrack-connection chain=forward comment="defconf: fasttrack6" \
    connection-state=established,related
add action=accept chain=forward comment=\
    "defconf: accept established,related,untracked" connection-state=\
    established,related,untracked
add action=drop chain=forward comment="defconf: drop invalid" \
    connection-state=invalid
add action=drop chain=forward comment=\
    "defconf: drop packets with bad src ipv6" src-address-list=bad_ipv6
add action=drop chain=forward comment=\
    "defconf: drop packets with bad dst ipv6" dst-address-list=bad_ipv6
add action=drop chain=forward comment="defconf: rfc4890 drop hop-limit=1" \
    hop-limit=equal:1 protocol=icmpv6
add action=accept chain=forward comment="defconf: accept ICMPv6" protocol=\
    icmpv6
add action=accept chain=forward comment="defconf: accept HIP" protocol=139
add action=accept chain=forward comment="defconf: accept IKE" dst-port=\
    500,4500 protocol=udp
add action=accept chain=forward comment="defconf: accept ipsec AH" protocol=\
    ipsec-ah
add action=accept chain=forward comment="defconf: accept ipsec ESP" protocol=\
    ipsec-esp
add action=accept chain=forward comment=\
    "defconf: accept all that matches ipsec policy" ipsec-policy=in,ipsec
add action=drop chain=forward comment=\
    "defconf: drop everything else not coming from LAN" in-interface-list=\
    !LAN
/ipv6 nd
# automatic dns option advertising is not started, re-apply dns config
set [ find default=yes ] advertise-dns=yes
/system identity
set name=hEX-A
/tool mac-server
set allowed-interface-list=LAN
/tool mac-server mac-winbox
set allowed-interface-list=LAN
/interface bridge port
add bridge=bridge comment=defconf interface=ether2
add bridge=bridge comment=defconf interface=ether3
add bridge=bridge comment=defconf interface=ether4
add bridge=bridge comment=defconf interface=ether5
add bridge=bridge comment=defconf interface=sfp1
