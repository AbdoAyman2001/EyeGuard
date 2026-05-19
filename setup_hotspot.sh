#!/bin/bash
# Eye Guard Hotspot Setup Script
# Creates a WiFi hotspot with captive portal + DNS hijacking
set -e

SSID="Eye Guard"
HOTSPOT_IP="192.168.4.1"
HOTSPOT_CON="eyeguard-hotspot"

echo "=== Eye Guard Hotspot Setup ==="

# 1. Delete any existing hotspot connections
echo "[1/7] Removing old hotspot connections..."
sudo nmcli connection delete "$HOTSPOT_CON" 2>/dev/null || true
sudo nmcli connection delete "saher-hotspot" 2>/dev/null || true

# 2. Configure dnsmasq for DNS hijacking
echo "[2/7] Configuring DNS hijacking..."
sudo mkdir -p /etc/NetworkManager/dnsmasq-shared.d
cat <<EOF | sudo tee /etc/NetworkManager/dnsmasq-shared.d/eyeguard-captive.conf > /dev/null
address=/#/$HOTSPOT_IP
dhcp-option=114,http://$HOTSPOT_IP/
EOF

# 3. Create hotspot connection (open network, no password)
echo "[3/7] Creating hotspot: SSID=$SSID (open network)"
sudo nmcli connection add \
    type wifi \
    ifname wlan0 \
    con-name "$HOTSPOT_CON" \
    autoconnect yes \
    ssid "$SSID" \
    -- \
    wifi.mode ap \
    wifi.band bg \
    wifi.channel 6 \
    ipv4.method shared \
    ipv4.addresses "$HOTSPOT_IP/24" \
    connection.autoconnect-priority 100

# 4. Bring up the hotspot
echo "[4/7] Activating hotspot..."
sudo nmcli connection up "$HOTSPOT_CON"

# 5. Force ALL DNS queries through our server (iptables)
echo "[5/7] Setting up DNS redirect (iptables)..."
# Redirect any DNS query (UDP 53) from wlan0 clients to our dnsmasq
sudo iptables -t nat -A PREROUTING -i wlan0 -p udp --dport 53 -j DNAT --to-destination $HOTSPOT_IP:53
sudo iptables -t nat -A PREROUTING -i wlan0 -p tcp --dport 53 -j DNAT --to-destination $HOTSPOT_IP:53
# Also redirect any HTTP traffic to our server (belt and suspenders)
sudo iptables -t nat -A PREROUTING -i wlan0 -p tcp --dport 80 -j DNAT --to-destination $HOTSPOT_IP:80

# 6. Update config to use port 80
echo "[6/7] Setting api_port=80..."
python3 -c "
import json, os
cfg_path = '/home/abdo/drowsiness-detector/config.json'
if os.path.exists(cfg_path):
    with open(cfg_path) as f:
        cfg = json.load(f)
    cfg['api_port'] = 80
    with open(cfg_path, 'w') as f:
        json.dump(cfg, f, indent=2)
    print('  config.json updated: api_port=80')
else:
    print('  config.json not found, will use default')
"

# 7. Restart the service
echo "[7/7] Restarting drowsiness-detector..."
sudo systemctl restart drowsiness-detector

echo ""
echo "=== Setup Complete ==="
echo "  SSID:      $SSID (open network, no password)"
echo "  Dashboard: http://$HOTSPOT_IP/"
echo ""
echo "Connect your phone to '$SSID' WiFi."
echo "Android: tap 'Sign in to network' notification."
echo ""
echo "To revert to normal WiFi:"
echo "  sudo nmcli connection delete $HOTSPOT_CON"
echo "  sudo iptables -t nat -F"
echo "  sudo rm -f /etc/NetworkManager/dnsmasq-shared.d/eyeguard-captive.conf"
echo "  sudo nmcli device wifi connect <your-wifi-ssid> password <your-wifi-password>"
