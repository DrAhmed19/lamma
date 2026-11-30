#!/bin/bash
# لمّة: تجهيز جهاز السيرفر الخاص (Oracle Cloud، Ubuntu 22.04/24.04، ARM أو AMD).
# ينلصق بخانة cloud-init وقت إنشاء الجهاز، فيشتغل مرة وحدة أول ما يشتغل الجهاز.
# (أو يدوياً: sudo bash setup.sh)
#
# شنو يسوّي:
#  - Node.js 22 (يشغّل نفس سيرفر Cloudflare بـ wrangler dev، يعني workerd، بدون Cloudflare)
#  - Caddy: https تلقائي (شهادة Let's Encrypt) على <IP>.sslip.io بدون شراء دومين
#  - خدمة systemd اسمها lamma (ترجع تشتغل وحدها إذا وقفت أو الجهاز انطفى)
#  - يفتح المنافذ 80 و443 (صور Oracle تسد كلشي غير 22)
# الكود نفسه يوصله الـ CI (.github/workflows/build.yml) بكل رفعة على main.
set -eux
export DEBIAN_FRONTEND=noninteractive

apt-get update
apt-get install -y curl ca-certificates gnupg rsync debian-keyring debian-archive-keyring apt-transport-https iptables-persistent netfilter-persistent

# Node.js 22
curl -fsSL https://deb.nodesource.com/setup_22.x | bash -
apt-get install -y nodejs

# Caddy
curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' | gpg --dearmor --yes -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt' -o /etc/apt/sources.list.d/caddy-stable.list
apt-get update
apt-get install -y caddy

# المنافذ (صور Oracle بيها iptables يرفض كلشي غير ssh)
iptables -C INPUT -p tcp --dport 80 -j ACCEPT 2>/dev/null || iptables -I INPUT 1 -p tcp --dport 80 -j ACCEPT
iptables -C INPUT -p tcp --dport 443 -j ACCEPT 2>/dev/null || iptables -I INPUT 1 -p tcp --dport 443 -j ACCEPT
netfilter-persistent save

# أماكن الكود (يرفعه الـ CI بمستخدم ubuntu) والبيانات (الغرف، الإبلاغات)
mkdir -p /opt/lamma/server /var/lib/lamma
chown -R ubuntu:ubuntu /opt/lamma /var/lib/lamma

# السيرفر: نفس كود Cloudflare (server/src) يشتغل بـ workerd محلياً، والبيانات تنحفظ بـ /var/lib/lamma
cat > /etc/systemd/system/lamma.service <<'EOF'
[Unit]
Description=Lamma room server (workerd)
After=network-online.target
Wants=network-online.target

[Service]
User=ubuntu
WorkingDirectory=/opt/lamma/server
Environment=WRANGLER_SEND_METRICS=false
Environment=CI=1
ExecStart=/usr/bin/npx wrangler dev --ip 127.0.0.1 --port 8787 --persist-to /var/lib/lamma --show-interactive-dev-session=false --live-reload=false
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable lamma

# ubuntu يگدر يعيد تشغيل الخدمة بس (للـ CI)
echo 'ubuntu ALL=(root) NOPASSWD: /usr/bin/systemctl restart lamma, /usr/bin/systemctl status lamma' > /etc/sudoers.d/lamma
chmod 440 /etc/sudoers.d/lamma

# https: <IP بشرطات>.sslip.io (مثلاً 1-2-3-4.sslip.io) يوصل لهذا الجهاز، وCaddy يجيب الشهادة وحده
IP=$(curl -fsS https://api.ipify.org)
DOMAIN="$(echo "$IP" | tr . -).sslip.io"
cat > /etc/caddy/Caddyfile <<EOF
$DOMAIN {
	encode gzip
	# صفحات wrangler الداخلية (أدوات تحكم) ما تطلع برا
	@internal path /cdn-cgi/*
	respond @internal 404
	reverse_proxy 127.0.0.1:8787 {
		# نفس رأس Cloudflare حتى حد الطلبات لكل IP يشتغل
		header_up Cf-Connecting-Ip {remote_host}
	}
}
EOF
systemctl restart caddy

echo "LAMMA READY: https://$DOMAIN" | tee /opt/lamma/READY
