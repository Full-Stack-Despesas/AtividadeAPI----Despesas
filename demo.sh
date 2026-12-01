#!/usr/bin/env bash
# Automatiza a demonstração: sobe front, API e banco e alterna o banco da API.
#
#   ./demo.sh local    front + API + MySQL, tudo em containers (Parte A e experimento)
#   ./demo.sh tidb     API passa a usar o TiDB, o mesmo banco da Azure Function (Parte B)
#   ./demo.sh status   containers, health da API e teste da Function
#   ./demo.sh token    imprime um JWT válido. Uso: TOKEN=$(./demo.sh token)
#   ./demo.sh metricas execuções da Azure Function por minuto (métricas da Azure, atualiza a cada 15 s)
#   ./demo.sh down     para e remove os containers (mantém o volume do MySQL)
set -euo pipefail

cd "$(dirname "$0")"

API=http://localhost:3000/api/v2
WEB=http://localhost:5173
FUNC=${VITE_FUNCTION_URL:-https://func-despesas-25558.azurewebsites.net/api}
ENV_AZURE=~/azure-despesas.env
LOGIN_EMAIL=${LOGIN_EMAIL:-lorenzo@email.com}
LOGIN_PASS=${LOGIN_PASS:-123456}

info() { printf '\033[1;34m==>\033[0m %s\n' "$*" >&2; }
erro() { printf '\033[1;31mERRO:\033[0m %s\n' "$*" >&2; exit 1; }

checar_porta_front() {
  # Um "npm run dev" esquecido ocupa a 5173 e impede o container "web" de subir
  if ss -ltnp 2>/dev/null | grep -q ':5173 ' && ! docker ps --format '{{.Names}}' | grep -qx despesas-web; then
    erro "a porta 5173 está ocupada (um 'npm run dev' aberto?). Feche-o e rode de novo."
  fi
}

esperar_api() {
  info "Aguardando a API responder em $API/health ..."
  for _ in $(seq 1 60); do
    if curl -sf "$API/health" >/dev/null 2>&1; then
      curl -s "$API/health" >&2; echo >&2
      return 0
    fi
    sleep 2
  done
  docker compose logs --tail 30 api >&2
  erro "a API não respondeu em 2 minutos (logs acima)."
}

gerar_token() {
  curl -sf -X POST "$API/auth/login" -H 'Content-Type: application/json' \
    -d "{\"email\":\"$LOGIN_EMAIL\",\"password\":\"$LOGIN_PASS\"}" \
    | node -pe 'JSON.parse(require("fs").readFileSync(0)).data.token' \
    || erro "não consegui fazer login com $LOGIN_EMAIL (a API está no ar?)."
}

carregar_azure() {
  [ -f "$ENV_AZURE" ] || erro "arquivo $ENV_AZURE não encontrado (credenciais do TiDB)."
  # shellcheck disable=SC1090
  source "$ENV_AZURE"
}

case "${1:-}" in
  local)
    checar_porta_front
    info "Subindo db + api + web (API usando o MySQL do container)"
    docker compose up -d --build
    esperar_api
    docker compose ps
    info "Front-end: $WEB   |   API: $API   |   login: $LOGIN_EMAIL / $LOGIN_PASS"
    ;;
  tidb)
    carregar_azure
    info "Recriando só a API apontando para o TiDB (mesmo banco da Azure Function)"
    docker compose -f docker-compose.yml -f docker-compose.tidb.yml up -d --build api
    esperar_api
    info "Front-end: $WEB   |   para voltar ao banco local: ./demo.sh local"
    ;;
  status)
    docker compose ps
    info "Health da API"
    curl -s -w "\nHTTP %{http_code}\n" "$API/health" || echo "API fora do ar"
    info "Front-end"
    curl -s -o /dev/null -w "HTTP %{http_code}\n" "$WEB" || echo "front fora do ar"
    info "Azure Function ($FUNC/categorias)"
    if TOKEN=$(gerar_token 2>/dev/null); then
      curl -s -o /dev/null -w "HTTP %{http_code} em %{time_total}s\n" \
        -H "Authorization: Bearer $TOKEN" "$FUNC/categorias"
    else
      echo "sem token (a API precisa estar no ar para gerar o JWT)"
    fi
    ;;
  token)
    gerar_token
    ;;
  metricas)
    carregar_azure
    command -v az >/dev/null || erro "Azure CLI (az) não encontrado."
    APP_NAME=${FUNC_APP:-func-despesas-25558}
    ID=$(az functionapp show -g "$RG" -n "$APP_NAME" --query id -o tsv) || erro "não encontrei a Function App $APP_NAME (rode 'az login')."
    info "Execuções da Function $APP_NAME (Ctrl+C para sair). As métricas chegam com 1 a 3 min de atraso."
    while true; do
      az monitor metrics list --resource "$ID" \
        --metric OnDemandFunctionExecutionCount OnDemandFunctionExecutionUnits \
        --interval PT1M --aggregation Total --offset 20m -o json \
      | python3 -c '
import json, sys
from datetime import datetime
d = {m["name"]["value"]: m["timeseries"][0]["data"] if m["timeseries"] else [] for m in json.load(sys.stdin)["value"]}
units = {p["timeStamp"]: p.get("total") or 0 for p in d.get("OnDemandFunctionExecutionUnits", [])}
print("\033[2J\033[H", end="")
print(f"Azure Function: execuções por minuto (últimos 20 min) · atualizado {datetime.now():%H:%M:%S}\n")
print(f"{"minuto":>6}  {"execuções":>9}  {"GB-s":>6}")
total = 0
for p in d.get("OnDemandFunctionExecutionCount", []):
    n = int(p.get("total") or 0)
    total += n
    hora = datetime.fromisoformat(p["timeStamp"].replace("Z", "+00:00")).astimezone()
    gbs = units.get(p["timeStamp"], 0) / 1024 / 1000   # unidades = MB·ms
    barra = "#" * min(n, 40)
    print(f"{hora:%H:%M}  {n:>9}  {gbs:>6.1f}  {barra}" if n else f"{hora:%H:%M}  {"·":>9}")
print(f"\ntotal: {total} execuções. No plano on-demand, minuto sem execução não gera cobrança de execução.")
'
      sleep 15
    done
    ;;
  down)
    info "Parando e removendo os containers (o volume db_data é mantido)"
    docker compose down
    ;;
  *)
    sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'
    exit 1
    ;;
esac
