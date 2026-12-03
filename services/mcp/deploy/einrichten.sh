#!/usr/bin/env bash
# SPDX-License-Identifier: AGPL-3.0-only
# SPDX-FileCopyrightText: 2026 Elija Samuel Friedrich-Ulrich
#
# Stellt den Publit-MCP-Server (services/mcp) auf dem eigenen Server unter https://mcp.publit.eu/mcp bereit.
# Auf dem Mac im Publit-Repo ausführen:   bash services/mcp/deploy/einrichten.sh
# Vorher: DNS-Eintrag A mcp.publit.eu -> IP des Servers (Hetzner konsoleH).
# Kann noch einmal laufen (Update): Code wird ersetzt, Dienst neu gestartet, der Rest bleibt.
# Rückbau: bash services/mcp/deploy/einrichten.sh --entfernen
#
# Hinweis: Solange PUBLIT_ROUTER auf Transitous zeigt, ist das nur ein Test (ChatGPT-Entwicklermodus).
# Für das öffentliche Verzeichnis braucht es Transitous' Erlaubnis oder den eigenen MOTIS-Server.
set -euo pipefail

VPS="${VPS:-openclaw-vps}"
DOMAIN="${DOMAIN:-mcp.publit.eu}"
PORT="${PORT:-8791}"
HOST_IP="${HOST_IP:-172.21.0.1}"      # Gateway des Docker-Netzes, in dem der Caddy-Container läuft
BRIDGE="${BRIDGE:-br-2a764a109614}"   # Netzwerkbrücke dieses Docker-Netzes (für die Firewall-Regel)
APP=/opt/publit-mcp
CADDY=/opt/edge-caddy/Caddyfile
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# One SSH connection for all steps: the server's firewall rate-limits new SSH connections (ufw limit),
# and a dozen separate logins in a few seconds get refused.
ssh() { command ssh -o ControlMaster=auto -o ControlPath="/tmp/publit-mcp-ssh-%C" -o ControlPersist=120 "$@"; }

step() { printf '\n== %s\n' "$*"; }
fail() { printf 'Abbruch: %s\n' "$*" >&2; exit 1; }

caddy_apply() { # $1 = Befehl, der den Caddyfile ändert (läuft auf dem Server)
  ssh "$VPS" "set -e; BAK=$CADDY.bak-publit-mcp-\$(date +%Y%m%d-%H%M%S); sudo cp -p $CADDY \"\$BAK\"; echo \"Sicherung: \$BAK\"
    $1
    if sudo docker exec edge-caddy caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile >/dev/null 2>&1; then
      sudo docker exec edge-caddy caddy reload --config /etc/caddy/Caddyfile --adapter caddyfile >/dev/null 2>&1 && echo 'Caddy neu geladen'
    else sudo cp \"\$BAK\" $CADDY; echo 'Caddy-Prüfung fehlgeschlagen, Sicherung zurückgespielt'; exit 1; fi"
}

if [ "${1:-}" = "--entfernen" ]; then
  step "Rückbau mcp.publit.eu"
  ssh "$VPS" "sudo systemctl disable --now publit-mcp 2>/dev/null || true; sudo rm -f /etc/systemd/system/publit-mcp.service; sudo systemctl daemon-reload"
  caddy_apply "sudo python3 - <<'PY'
import re; p='$CADDY'; s=open(p).read()
s=re.sub(r'\n# Publit MCP server.*?\n$DOMAIN \{.*?\n\}\n', '\n', s, flags=re.S); open(p,'w').write(s)
PY"
  ssh "$VPS" "yes | sudo ufw delete allow in on $BRIDGE to $HOST_IP port $PORT proto tcp 2>/dev/null || true; sudo rm -rf $APP; sudo userdel publit-mcp 2>/dev/null || true; echo entfernt"
  exit 0
fi

step "0. Prüfen"
command -v git >/dev/null || fail "git fehlt"
ssh "$VPS" 'node -e "process.exit(+process.versions.node.split(\".\")[0] >= 20 ? 0 : 1)"' || fail "Auf dem Server fehlt Node 20 oder neuer."
IP="$(ssh "$VPS" 'curl -fsS4 https://api.ipify.org' || true)"
DNS="$(dig +short "$DOMAIN" @1.1.1.1 | tail -1 || true)"
[ -n "$IP" ] && [ "$DNS" = "$IP" ] || fail "$DOMAIN zeigt noch nicht auf den Server ($DNS statt $IP). Erst den A-Eintrag setzen, dann ein paar Minuten warten."
ssh "$VPS" "df -h / | tail -1"

step "1. Benutzer publit-mcp"
ssh "$VPS" 'id publit-mcp >/dev/null 2>&1 || sudo useradd --system --home-dir /opt/publit-mcp --no-create-home --shell /usr/sbin/nologin publit-mcp; echo ok'

step "2. Code hochladen (nur services/mcp, ohne node_modules)"
TAR="$(mktemp -t publit-mcp).tar"
ROOT="$(git -C "$HERE" rev-parse --show-toplevel)"
git -C "$ROOT" archive --format=tar -o "$TAR" "HEAD:services/mcp"
tar -tf "$TAR" | grep -qx 'package-lock.json' || fail "package-lock.json fehlt im Paket ($TAR)."
ssh "$VPS" "cat > /tmp/publit-mcp.tar" < "$TAR" && rm -f "$TAR"
ssh "$VPS" "set -e; sudo rm -rf $APP.neu; sudo install -d -m 755 $APP.neu; sudo tar -xf /tmp/publit-mcp.tar -C $APP.neu; rm -f /tmp/publit-mcp.tar
  cd $APP.neu; ls -A; sudo npm ci --omit=dev --no-audit --no-fund >/dev/null; sudo chown -R root:root $APP.neu
  sudo rm -rf $APP.alt; if [ -d $APP ]; then sudo mv $APP $APP.alt; fi; sudo mv $APP.neu $APP; echo 'Code bereit in $APP'"

step "3. systemd-Dienst publit-mcp ($HOST_IP:$PORT)"
ssh "$VPS" "sudo tee /etc/systemd/system/publit-mcp.service >/dev/null <<UNIT
[Unit]
Description=Publit MCP server (ChatGPT/Claude app)
After=network.target docker.service

[Service]
User=publit-mcp
WorkingDirectory=$APP
Environment=PORT=$PORT HOST=$HOST_IP NODE_ENV=production
EnvironmentFile=-/etc/publit-mcp.env
ExecStart=/usr/bin/node src/http.js
Restart=on-failure
RestartSec=3
NoNewPrivileges=yes
ProtectSystem=strict
ProtectHome=yes
PrivateTmp=yes
PrivateDevices=yes
MemoryMax=256M

[Install]
WantedBy=multi-user.target
UNIT
sudo systemctl daemon-reload && sudo systemctl enable publit-mcp >/dev/null 2>&1 && sudo systemctl restart publit-mcp && sleep 2 && curl -fsS http://$HOST_IP:$PORT/health && echo"

step "4. Firewall (Caddy-Container -> $HOST_IP:$PORT)"
ssh "$VPS" "sudo ufw allow in on $BRIDGE to $HOST_IP port $PORT proto tcp comment publit-mcp >/dev/null && sudo ufw status | grep -E '$PORT' | head -2"

step "5. Caddy: $DOMAIN"
if ssh "$VPS" "sudo grep -q '^$DOMAIN ' $CADDY"; then echo "Block für $DOMAIN existiert schon"; else
  caddy_apply "printf '\n# Publit MCP server (systemd publit-mcp.service). No access log: nothing about the people asking is stored.\n$DOMAIN {\n\tencode gzip\n\treverse_proxy $HOST_IP:$PORT\n}\n' | sudo tee -a $CADDY >/dev/null"
fi

step "6. Test von außen"
sleep 5
curl -fsS "https://$DOMAIN/health" && echo
curl -fsS -X POST "https://$DOMAIN/mcp" -H 'Content-Type: application/json' -H 'Accept: application/json, text/event-stream' \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/list"}' | head -c 300; echo
echo "Fertig: https://$DOMAIN/mcp  (in ChatGPT: Einstellungen > Apps > Erweitert > Entwicklermodus > App erstellen)"
