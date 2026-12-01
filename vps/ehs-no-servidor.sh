#!/usr/bin/env bash
# Mentorixs — coloca o site do Mentorixs EHS no mesmo servidor da API do EPI.
# Uso (na pasta do site, no servidor):   bash ehs-no-servidor.sh        -> etapa 1: teste pelo IP, sem mexer no endereço
#                                       bash ehs-no-servidor.sh dominio -> etapa 2: liga o endereço ehs.mentorixs.com.br
# Pode rodar de novo à vontade: não duplica nada.
set -euo pipefail
SITE="$HOME/mentorixs-ehs"
EPI="$HOME/mentorixs-epi-servidor/mentorixs"
ETAPA=${1:-ip}
[ -f "$SITE/index.html" ] || { echo "Não achei o site em $SITE (rode: cd ~ && gh repo clone mentorixs-ehs)"; exit 1; }
[ -f "$EPI/docker-compose.yml" ] || { echo "Não achei o servidor do EPI em $EPI"; exit 1; }

# 1) o Caddy passa a enxergar a pasta do site (somente leitura)
python3 - "$EPI/docker-compose.yml" <<'PY'
import sys
p = sys.argv[1]; s = open(p).read()
if '/srv/ehs' not in s:
    s = s.replace("      - ./Caddyfile:/etc/caddy/Caddyfile:ro\n", "      - ./Caddyfile:/etc/caddy/Caddyfile:ro\n      - ${EHS_SITE:-/root/mentorixs-ehs}:/srv/ehs:ro\n", 1)
    open(p, 'w').write(s); print("compose: pasta do site ligada")
else: print("compose: já estava ligado")
PY
grep -q '^EHS_SITE=' "$EPI/.env" || echo "EHS_SITE=$SITE" >> "$EPI/.env"

# 2) o Caddy serve o site e manda /api para o servidor do EPI
BLOCO='	encode gzip
	header {
		X-Content-Type-Options "nosniff"
		Referrer-Policy "strict-origin-when-cross-origin"
		-Server
	}
	@api path /api/*
	handle @api {
		reverse_proxy api:3335
	}
	handle {
		root * /srv/ehs
		try_files {path} /index.html
		file_server
	}'
if ! grep -q '^:80 {' "$EPI/Caddyfile"; then printf '\n# Teste pelo IP (etapa 1)\n:80 {\n%s\n}\n' "$BLOCO" >> "$EPI/Caddyfile"; echo "Caddyfile: bloco do IP criado"; fi
if [ "$ETAPA" = "dominio" ] && ! grep -q '^ehs.mentorixs.com.br {' "$EPI/Caddyfile"; then
  printf '\n# Endereço do sistema (etapa 2)\nehs.mentorixs.com.br {\n%s\n}\n' "$BLOCO" >> "$EPI/Caddyfile"; echo "Caddyfile: bloco do endereço criado"
fi

# 3) o site se atualiza sozinho a cada 2 minutos (puxa o que foi publicado no GitHub)
echo "*/2 * * * * root HOME=/root git -C $SITE pull -q --ff-only >> /var/log/mentorixs-ehs-site.log 2>&1" > /etc/cron.d/mentorixs-ehs-site

# 4) reinicia só o Caddy
cd "$EPI/.."
docker compose -f mentorixs/docker-compose.yml --env-file mentorixs/.env up -d
sleep 3
docker compose -f mentorixs/docker-compose.yml --env-file mentorixs/.env ps
echo
if [ "$ETAPA" = "dominio" ]; then echo "Pronto (etapa 2). Confira: https://ehs.mentorixs.com.br"; else echo "Pronto (etapa 1). Teste no navegador: http://$(curl -s -m 5 ifconfig.me || echo 143.95.189.226)"; fi
