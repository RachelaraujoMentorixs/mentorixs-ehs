#!/bin/bash
# Diagnostica e conserta o HTTPS do ehs.mentorixs.com.br (sem precisar digitar barras nem tracos longos).
EPI="$(dirname "$(find "$HOME" -maxdepth 3 -name Caddyfile -path '*mentorixs*' 2>/dev/null | head -1)")"
echo "== Pasta do servidor: $EPI"
echo "== DNS do ehs aponta para:"; getent hosts ehs.mentorixs.com.br || echo "(sem resposta de DNS)"
echo "== IP desta maquina: $(curl -s https://api.ipify.org)"
echo "== Inicio do Caddyfile:"; head -12 "$EPI/Caddyfile"
if grep -qi 'staging' "$EPI/Caddyfile"; then
  echo "== Achei certificado de TESTE (staging); trocando pelo de producao"
  sed -i '/acme-staging/d;/acme_ca/d' "$EPI/Caddyfile"
  docker exec mentorixs-epi-caddy sh -c 'rm -rf /data/caddy/certificates/acme-staging*' 2>/dev/null
fi
docker compose -f "$EPI/docker-compose.yml" restart caddy >/dev/null 2>&1 || docker restart mentorixs-epi-caddy >/dev/null
echo "== Aguardando o certificado (60 segundos)..."; sleep 60
echo "== Mensagens do Caddy sobre o ehs:"
docker logs mentorixs-epi-caddy 2>&1 | grep 'ehs.mentorixs' | tail -6 | cut -c1-260
echo "== Teste HTTPS:"; curl -sI --max-time 15 https://ehs.mentorixs.com.br | head -3 || echo "falhou"
echo "Pronto. Me mande um print desta tela."
