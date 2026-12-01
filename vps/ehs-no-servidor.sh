#!/usr/bin/env bash
# Mentorixs — coloca o site do Mentorixs EHS no mesmo servidor da API do EPI.
# Uso (na pasta do site, no servidor):   bash ehs-no-servidor.sh        -> etapa 1: teste pelo IP, sem mexer no endereço
#                                       bash ehs-no-servidor.sh dominio -> etapa 2: liga o endereço ehs.mentorixs.com.br
# Pode rodar de novo à vontade: não duplica nada.
set -euo pipefail
SITE="$HOME/mentorixs-ehs"
CFG="$HOME/mentorixs-ehs-cfg"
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
s = open(p).read()
if '/srv/ehs-cfg' not in s:
    s = s.replace("      - ${EHS_SITE:-/root/mentorixs-ehs}:/srv/ehs:ro\n", "      - ${EHS_SITE:-/root/mentorixs-ehs}:/srv/ehs:ro\n      - ${EHS_CFG:-/root/mentorixs-ehs-cfg}:/srv/ehs-cfg:ro\n", 1)
    open(p, 'w').write(s); print("compose: pasta da configuração ligada")
PY
grep -q '^EHS_CFG=' "$EPI/.env" || echo "EHS_CFG=$CFG" >> "$EPI/.env"

# 1b) a configuração que o servidor entrega é a do site + o endereço do EPI neste mesmo servidor (o EPI completo, no mesmo endereço)
mkdir -p "$CFG"
cat > /usr/local/bin/mentorixs-ehs-config <<SH
#!/usr/bin/env bash
sed "s#modo: 'producao',#modo: 'producao', epiApiUrl: window.location.origin,#" "$SITE/config.js" > "$CFG/config.js.novo" && mv "$CFG/config.js.novo" "$CFG/config.js"
SH
chmod +x /usr/local/bin/mentorixs-ehs-config
mentorixs-ehs-config
grep -q epiApiUrl "$CFG/config.js" || { echo "Não consegui montar a configuração (config.js do site mudou de formato)"; exit 1; }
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
	@cfg path /config.js
	handle @cfg {
		root * /srv/ehs-cfg
		header Cache-Control "no-cache"
		file_server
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

# 2b) blocos que já existiam (etapa 1 de antes) ganham a entrega da configuração
python3 - "$EPI/Caddyfile" <<'PY'
import re, sys
p = sys.argv[1]; s = open(p).read()
api = "\t@api path /api/*\n\thandle @api {\n\t\treverse_proxy api:3335\n\t}\n"
cfg = "\t@cfg path /config.js\n\thandle @cfg {\n\t\troot * /srv/ehs-cfg\n\t\theader Cache-Control \"no-cache\"\n\t\tfile_server\n\t}\n"
n = len(re.findall(re.escape(api) + r"(?!\t@cfg)", s))
if n:
    s = re.sub(re.escape(api) + r"(?!\t@cfg)", lambda m: api + cfg, s); open(p, 'w').write(s); print("Caddyfile: configuração do EPI ligada em", n, "bloco(s) existente(s)")
PY

# 3) o site se atualiza sozinho a cada 2 minutos (puxa o que foi publicado no GitHub)
echo "*/2 * * * * root HOME=/root git -C $SITE pull -q --ff-only >> /var/log/mentorixs-ehs-site.log 2>&1 && /usr/local/bin/mentorixs-ehs-config" > /etc/cron.d/mentorixs-ehs-site

# 4) reinicia só o Caddy
cd "$EPI/.."
docker compose -f mentorixs/docker-compose.yml --env-file mentorixs/.env up -d
sleep 3
docker compose -f mentorixs/docker-compose.yml --env-file mentorixs/.env ps
echo
if [ "$ETAPA" = "dominio" ]; then echo "Pronto (etapa 2). Confira: https://ehs.mentorixs.com.br"; else echo "Pronto (etapa 1). Teste no navegador: http://$(curl -s -m 5 ifconfig.me || echo 143.95.189.226)"; fi
