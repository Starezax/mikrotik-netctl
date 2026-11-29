# 2026-11-19 15:50:23 by RouterOS 7.25.2
# software id = SMAU-DBK2
#
# model = E60iUGS
# serial number = HN10BW3KFMS
/ip dhcp-server network
add address=100.64.1.0/24 gateway=100.64.1.1
add address=100.64.2.0/24 gateway=100.64.2.1
add address=100.64.3.0/24 gateway=100.64.3.1
/ip pool
add name=isp-a ranges=100.64.1.2
add name=isp-b ranges=100.64.2.2
add name=isp-c ranges=100.64.3.2
/ip address
add address=203.0.113.11/24 interface=ether1 network=203.0.113.0
add address=203.0.113.12/24 interface=ether1 network=203.0.113.0
add address=203.0.113.13/24 interface=ether1 network=203.0.113.0
add address=100.64.1.1/24 interface=ether2 network=100.64.1.0
add address=100.64.2.1/24 interface=ether3 network=100.64.2.0
add address=100.64.3.1/24 interface=ether4 network=100.64.3.0
add address=192.168.88.2/24 interface=ether5 network=192.168.88.0
/ip dhcp-server
add address-pool=isp-a interface=ether2 name=isp-a
add address-pool=isp-b interface=ether3 name=isp-b
add address-pool=isp-c interface=ether4 name=isp-c
/ip firewall nat
add action=src-nat chain=srcnat comment=ISP-A out-interface=!ether2 \
    src-address=100.64.1.0/24 to-addresses=203.0.113.11
add action=src-nat chain=srcnat comment=ISP-B out-interface=!ether3 \
    src-address=100.64.2.0/24 to-addresses=203.0.113.12
add action=src-nat chain=srcnat comment=ISP-C out-interface=!ether4 \
    src-address=100.64.3.0/24 to-addresses=203.0.113.13
add action=dst-nat chain=dstnat comment="p2p port mapping" dst-address=\
    203.0.113.11 dst-port=13233 protocol=udp to-addresses=100.64.1.2
add action=masquerade chain=srcnat comment=provisioning out-interface=ether5
/ip route
add dst-address=172.16.100.0/24 gateway=203.0.113.200
/system identity
set name=INET
