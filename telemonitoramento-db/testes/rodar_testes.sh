#!/usr/bin/env bash
# Cria um banco descartável, instala o motor e roda os cenários de teste.
# Uso: ./testes/rodar_testes.sh   (conexão pelas variáveis PGHOST/PGUSER/...)
set -euo pipefail
DIR="$(cd "$(dirname "$0")/.." && pwd)"
DB="telemon_teste_$$"
trap 'dropdb --if-exists "$DB" >/dev/null 2>&1 || true' EXIT
createdb "$DB"
"$DIR/instalar.sh" "$DB" > /dev/null
psql -X -d "$DB" -v ON_ERROR_STOP=1 -f "$DIR/testes/cenarios.sql" 2>&1 \
  | sed -E 's/^psql:[^ ]+ (NOTICE|ERROR):  /\1 /; s/^NOTICE //'
