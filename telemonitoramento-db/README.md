# Banco de dados · Telemonitoramento na APS

Estrutura do banco (PostgreSQL 14+) do sistema de telemonitoramento e o
catálogo das **matrizes de priorização** do *Protocolo de Telemonitoramento
na APS* (SEMSA Manaus, 13/11/2026, capítulos 6, 8, 9 e 11).

O cidadão é acompanhado por linha de cuidado com contatos **síncronos** ou
**assíncronos**. A cada medição, achado ou orientação avaliada, a
classificação (escore A+B+C+D+E e prioridade BAIXA, MODERADA ou ALTA) deve ser
recalculada. Este repositório entrega:

- **a estrutura**: tabelas, chaves, restrições, índices e dicionário de dados;
- **o catálogo**: as cinco matrizes (HAS, DM, PNAR, TB, COVID-19) gravadas
  como dados;
- **a especificação** das regras de cálculo, alertas e fila, para a equipe
  implementar.

Não há funções nem gatilhos de banco: o motor será implementado pela
aplicação, conforme [docs/especificacao_do_motor.md](docs/especificacao_do_motor.md).

## Conteúdo

| Arquivo | O que é |
|---|---|
| `sql/01_estrutura.sql` | DDL do schema `telemon` com `COMMENT ON` em tabelas e colunas |
| `sql/02_catalogo.sql` | Dados do catálogo: parâmetros, faixas, linhas, fatores, códigos CID/CIAP e as 5 matrizes |
| `telemonitoramento.dbml` | A mesma estrutura em DBML, para [dbdiagram.io](https://dbdiagram.io) e ferramentas DBML |
| `instalar.sh` | Roda os dois arquivos num banco vazio e ajusta o fuso para `America/Manaus` |
| `docs/especificacao_do_motor.md` | Regras de cálculo, alertas, adesão, agenda e fila, com exemplo |
| `docs/dicionario_de_dados.md` | Dicionário de dados gerado do banco (colunas, domínios, chaves) |

## Instalação

```bash
createdb telemonitoramento
```

```bash
./instalar.sh telemonitoramento
```

A conexão usa as variáveis padrão do psql (`PGHOST`, `PGPORT`, `PGUSER`,
`PGPASSWORD`). Para conferir a matriz carregada:

```bash
psql -d telemonitoramento -c "SELECT dimensao, nivel, pontos, regra FROM telemon.vw_matriz_regras WHERE linha_cuidado = 'HAS' ORDER BY item, dimensao, pontos"
```

## Modelo

```mermaid
erDiagram
    linha_cuidado ||--o{ matriz : "versões"
    matriz ||--o{ criterio : "dimensões A-E"
    matriz ||--o{ gatilho : "ações sem pontos"
    criterio ||--o{ regra : "OU"
    gatilho ||--o{ regra : "OU"
    regra ||--|{ regra_condicao : "E"
    regra_condicao }o--o| fator : "FATOR"
    regra_condicao }o--o| tipo_medicao : "MEDICAO"
    regra_condicao }o--o| tipo_evento : "EVENTO"
    fator ||--o{ grupo_fator : "agrupa"
    fator ||--o{ fator_codigo_clinico : "CID-10 / CIAP-2"

    unidade_saude ||--o{ cidadao : "referência"
    cidadao ||--o{ acompanhamento : "uma por linha ativa"
    linha_cuidado ||--o{ acompanhamento : "linha"
    cidadao ||--o{ problema_condicao : "PEC"
    cidadao ||--o{ contato : "síncrono / assíncrono"
    cidadao ||--o{ medicao : ""
    cidadao ||--o{ achado : "fator presente"
    cidadao ||--o{ evento_assistencial : "urgência, internação"
    contato ||--o{ orientacao : "dada / avaliada"
    acompanhamento ||--o{ classificacao : "histórico"
    acompanhamento ||--o{ alerta : "SLA"
    matriz ||--o{ classificacao : "versão usada"
    gatilho ||--o{ alerta : ""

    acompanhamento {
        bigint id PK
        bigint cidadao_id FK
        text linha_cuidado FK
        text status "ATIVO / ENCERRADO"
        int intervalo_pactuado_dias
        int questionarios_por_mes
        text desfecho
        bigint classificacao_atual_id FK
    }
    classificacao {
        bigint id PK
        bigint acompanhamento_id FK
        int matriz_id FK
        int pontos_a
        int pontos_b
        int pontos_c
        int pontos_d
        int pontos_e
        int escore
        text prioridade FK
        boolean alerta_vital
        jsonb detalhe
    }
    criterio {
        int id PK
        int matriz_id FK
        char dimensao "A B C D E"
        text grupo
        text nivel
        int pontos
    }
    regra_condicao {
        int id PK
        int regra_id FK
        text tipo
        text operador
        numeric v1
        numeric v2
    }
    alerta {
        bigint id PK
        bigint acompanhamento_id FK
        text tipo
        text status
        timestamptz prazo_em
        boolean exige_contato
    }
```

O diagrama completo, com todas as colunas, está em `telemonitoramento.dbml`
(seção [Versão DBML](#versão-dbml)).

Três blocos:

1. **Catálogo** (`linha_cuidado` a `regra_condicao`): o que a matriz diz.
   Muda só com nova versão do protocolo.
2. **Dados operacionais** (`cidadao` a `orientacao`): o que acontece com o
   cidadão. Entram pelo SIT, pelo PEC e pelo automonitoramento.
3. **Resultado** (`classificacao`, `alerta`): o que o motor calcula. O
   histórico só ganha uma linha quando o resultado muda, e o `detalhe` (jsonb)
   guarda os critérios atendidos e as evidências.

## Versão DBML

`telemonitoramento.dbml` descreve as 24 tabelas com colunas, tipos, padrões,
`CHECK`s, chaves estrangeiras (com `ON DELETE CASCADE`), índices e as
descrições de tabelas e colunas. As tabelas estão em três grupos coloridos:
catálogo, operacional e resultado.

- **Ver o diagrama**: colar o conteúdo em [dbdiagram.io](https://dbdiagram.io/d).
- **Gerar SQL a partir do DBML**: `npx @dbml/cli dbml2sql telemonitoramento.dbml --postgres`.

A fonte da verdade continua sendo `sql/01_estrutura.sql`; o DBML foi gerado a
partir do banco instalado. Exportado de volta para PostgreSQL, ele reproduz a
mesma estrutura, exceto quatro pontos que o DBML não representa, anotados nas
próprias tabelas:

| No banco | No DBML |
|---|---|
| Índices únicos parciais (`acompanhamento_um_ativo_por_linha`, `alerta_um_pendente`, `matriz_uma_ativa_por_linha`) | Índice comum, com nota `WHERE ...` |
| Coluna gerada `alerta.gatilho_chave` | `int`, com nota |
| FK adiável `acompanhamento.classificacao_atual_id` | FK comum, com nota |
| Colunas `DESC` em índices e a visão `vw_matriz_regras` | Ordem ascendente (nota) / ausente |

Depois de mudar a estrutura, um DBML bruto pode ser extraído do banco com
`npx @dbml/cli db2dbml postgres <url-de-conexão>`.

## Como a matriz vira dados

Cada linha das tabelas do protocolo é um **critério** (dimensão, nível,
pontos). Um critério é atendido se **alguma** de suas **regras** for
verdadeira; uma regra é verdadeira se **todas** as suas **condições** forem.

Exemplo, HAS dimensão A, nível Crítico (6 pontos): "≥ 180/110 com sintomas de
alarme".

| Regra (OU) | Condições (E) |
|---|---|
| 9 | `MEDICAO` PAS, `PIOR` em 72 h, `>= 180` **E** `FATOR` do grupo `ALARME_HAS` |
| 10 | `MEDICAO` PAD, `PIOR` em 72 h, `>= 110` **E** `FATOR` do grupo `ALARME_HAS` |

Pontos da dimensão: em A, B, C e D vale o critério atendido mais grave; em E
cada fator customizável tem seu próprio `grupo` e os grupos se somam (idade
≥ 60 +2, psicológico +2...).

Os **gatilhos** são regras que não somam pontos, mas geram uma ação: alerta de
24 h, navegação à APS, prioridade ALTA forçada ou roteamento a outra linha
(ex.: gestante com HAS → PNAR).

Fatores vêm de duas fontes: `achado` (registrado no SIT, com validade) e
`problema_condicao` (PEC), traduzido por prefixo de CID-10/CIAP-2 em
`fator_codigo_clinico`.

Os tipos de condição e a semântica exata estão na
[especificação](docs/especificacao_do_motor.md#3-avaliação-de-uma-condição-regra_condicao).

## Protocolo → banco

| Protocolo | Onde está |
|---|---|
| 6.2 Dimensões A–E, nível mais grave, E aditivo | `criterio.dimensao`, `criterio.grupo`, `criterio.pontos` |
| 6.3 Faixas 0–5 / 6–10 / > 10 e modalidade | `faixa_prioridade` |
| 6.3 Criticidade 6 → contato em 24 h | `parametro` `PONTOS_ALERTA_VITAL`, `PRAZO_ALERTA_VITAL_HORAS`; `alerta` tipo `CRITICIDADE_VITAL` |
| 6.3 Escore > 10 → contato em 72 h | `parametro` `PRAZO_ESCORE_ALTO_HORAS`; `alerta` tipo `ESCORE_ALTO` |
| 6.4–6.5 Cadência síncrona, automonitoramento, reavaliação trimestral | `faixa_prioridade`, `acompanhamento.intervalo_pactuado_dias`, `questionarios_por_mes` |
| 6.6 Fila 30/30/25/10/5 % | `parametro` `FILA_PCT_*` |
| 8.1–8.5 Matrizes HAS, DM, PNAR, TB, COVID | `matriz`, `criterio`, `regra`, `regra_condicao`, `gatilho` |
| 8.x Média das 3 últimas PA; pior valor em 72 h | `regra_condicao.agregacao` `MEDIA_ULTIMAS` / `PIOR`, `janela_horas` |
| 8.1–8.2 Gestante na HAS/DM → PNAR | gatilho `ROTEAMENTO_PNAR` |
| 8.4 Faltoso de TDO → prioridade alta | gatilho `FALTOSO_TDO` (`PRIORIDADE_ALTA`) |
| 9.1 Adesão = cumpridas ÷ selecionadas | `orientacao`; condição `ADESAO` |
| 9.2 Sinais de alerta | gatilhos `ALERTA_24H` / `NAVEGACAO_APS` |
| 11 Desfechos e perda de seguimento | `acompanhamento.desfecho`; `parametro` `TENTATIVAS_PERDA_SEGUIMENTO`; `alerta` tipo `PERDA_SEGUIMENTO` |
| 13 Indicador 5, contato no prazo | `alerta.prazo_em`, `alerta.contatado_em` |
| Sífilis, hanseníase, HPV (sem matriz) | `linha_cuidado.possui_matriz = false`; `INTERVALO_SEM_MATRIZ_DIAS` |

## Catálogo carregado

| Item | Quantidade |
|---|---|
| Linhas de cuidado | 8 (5 com matriz) |
| Matrizes (v2, vigentes desde 13/11/2026) | 5 |
| Critérios | 69 |
| Gatilhos | 7 |
| Regras / condições | 131 / 143 |
| Fatores / grupos / códigos CID-CIAP | 107 / 127 vínculos / 138 |
| Tipos de medição / evento | 12 / 2 |
| Parâmetros | 13 |

## Pendências de validação clínica

O PDF não traz as planilhas do Anexo A ("MATRIZ ... v2 corrigida"). O
catálogo usa os definidores **citados no texto** do protocolo; as listas
completas devem ser conferidas com as planilhas.

Itens marcados `CONFIRMAR` no catálogo:

| Item | Valor adotado | Onde |
|---|---|---|
| HAS, E: risco cardiovascular HEARTS alto / muito alto | +3 / +5 | `criterio` 12 e 13 |
| PNAR, E: idade materna ≤ 19 ou ≥ 35 (pontos não informados) | +2 | `criterio` 40 |
| Validade de sintomas e sinais sem registro de fim | 15 dias | `fator.validade_dias` |
| Baixa renda e moradia precária como barreira **moderada** | C = 2 | `grupo_fator` `BARREIRA_MODERADA` |
| Prazo para a supervisão decidir perda de seguimento | 72 h | `parametro` `PRAZO_PERDA_SEGUIMENTO_HORAS` |
| Intervalo para nova tentativa após contato sem sucesso | 24 h | `parametro` `RETENTATIVA_HORAS` |

Outras decisões de interpretação, todas editáveis no catálogo:

- **Desempates do 6.2**: cada barreira está num só nível; risco alimentar em
  "moderada"; desemprego e analfabetismo em "grave".
- **Pisos**: a dimensão A de cada matriz tem um nível Leve (1 ponto) que
  sempre vale. Quem está na linha tem ao menos criticidade 1.
- **Janelas** (`regra_condicao.janela_horas`): na HAS, a última PA e a média
  das 3 últimas consideram leituras de até 180 dias; no PNAR, PA e proteinúria
  de até 30 dias; no DM, HbA1c de até 365 dias e glicemia de jejum (gatilho)
  de até 72 h. "Pior em 72 h" segue o texto do protocolo.

## Alterar uma matriz

Não editar a matriz vigente: o histórico de classificações referencia a
versão usada (`classificacao.matriz_id`).

1. Inserir a nova versão em `matriz` com `ativa = false`.
2. Inserir seus critérios, gatilhos, regras e condições.
3. Numa transação, marcar a anterior `ativa = false` e a nova `ativa = true`.
   O índice `matriz_uma_ativa_por_linha` impede duas ativas.
4. Reclassificar os acompanhamentos ativos da linha.

Mudanças de parâmetros (`parametro`) e de fatores, grupos e códigos valem
imediatamente para todas as matrizes.
