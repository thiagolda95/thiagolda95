#!/usr/bin/env bash
# Instala o motor de priorização num banco PostgreSQL (14+).
# Uso:  ./instalar.sh [nome_do_banco]          (padrão: telemonitoramento)
# Conexão pelas variáveis padrão do psql: PGHOST, PGPORT, PGUSER, PGPASSWORD.
set -euo pipefail
DB="${1:-telemonitoramento}"
DIR="$(cd "$(dirname "$0")" && pwd)"
for f in 01_estrutura 02_motor 03_fila_e_paineis 04_matrizes; do
  echo ">> $f.sql"
  psql -X -q -v ON_ERROR_STOP=1 -d "$DB" -f "$DIR/sql/$f.sql" > /dev/null
done
psql -X -q -d "$DB" -c "ALTER DATABASE \"$DB\" SET timezone = 'America/Manaus'"
echo "Motor instalado no banco \"$DB\" (schema telemon)."
