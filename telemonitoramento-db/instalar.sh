#!/usr/bin/env bash
# Cria a estrutura do banco do telemonitoramento e carrega o catálogo das matrizes.
# Uso:  ./instalar.sh [nome_do_banco]          (padrão: telemonitoramento)
# O banco deve existir e estar vazio (sem o schema telemon).
# Conexão pelas variáveis padrão do psql: PGHOST, PGPORT, PGUSER, PGPASSWORD.
set -euo pipefail
DB="${1:-telemonitoramento}"
DIR="$(cd "$(dirname "$0")" && pwd)"
for f in 01_estrutura 02_catalogo; do
  echo ">> $f.sql"
  psql -X -q -v ON_ERROR_STOP=1 -d "$DB" -f "$DIR/sql/$f.sql" > /dev/null
done
# Fuso do protocolo (SEMSA Manaus): afeta datas exibidas e o cálculo de idade por data.
psql -X -q -d "$DB" -c "ALTER DATABASE \"$DB\" SET timezone = 'America/Manaus'"
echo "Banco \"$DB\" pronto (schema telemon)."
