# Especificação do motor de priorização

Regras que a aplicação deve implementar sobre o banco (`schema telemon`) para
classificar cada acompanhamento, gerar alertas e montar a fila do operador.
Base: capítulos 6, 8, 9, 11 e 13 do *Protocolo de Telemonitoramento na APS*
(SEMSA Manaus, 13/11/2026).

O banco guarda as matrizes como **dados** (`criterio` → `regra` →
`regra_condicao`). O motor não deve ter regra clínica escrita no código: ele
lê o catálogo e aplica os passos abaixo. Assim, uma mudança de matriz é um
`INSERT`/`UPDATE` no catálogo (nova versão em `matriz`), sem nova versão do
sistema.

Valores entre `{}` são chaves da tabela `parametro`.

---

## 1. Quando reclassificar

Reclassificar **todos os acompanhamentos ATIVOS do cidadão** cujas linhas
tenham matriz (`linha_cuidado.possui_matriz`) quando:

| Evento | Motivo sugerido (`classificacao.motivo`) |
|---|---|
| inclusão de acompanhamento | `inclusão no telemonitoramento` |
| inserção, alteração ou exclusão em `medicao`, `achado`, `problema_condicao`, `evento_assistencial`, `orientacao` | `medicao (insert)`, `achado (update)`... |
| alteração de `cidadao.data_nascimento` | `data de nascimento alterada` |
| rotina diária (ex.: 06:00) | `rotina diária` |

Os dados são do **cidadão**, não da linha: uma glicemia registrada no
acompanhamento de HAS também conta para o de DM.

A rotina diária é necessária porque condições mudam sem dado novo: a "pior
leitura em 72 h" sai da janela, urgências saem dos 6 meses, sintomas vencem
(`fator.validade_dias`) e o cidadão faz aniversário.

Em cargas em lote (importação do PEC), reclassificar cada cidadão **uma vez**
ao final, não a cada linha.

Referência de tempo: todas as janelas são calculadas a partir de um instante
`ref` (normalmente `now()`). Datas e idade usam o fuso `America/Manaus`
(configurado no banco por `instalar.sh`).

---

## 2. Fatores ativos do cidadão em `ref`

Um fator está ativo se vier de qualquer uma das fontes:

**a) `achado`**
- `inicio_em <= ref`
- `fim_em IS NULL OR fim_em > ref`
- se `fator.validade_dias` não for nulo: `inicio_em > ref - validade_dias`

**b) `problema_condicao` (PEC)**
- `situacao = 'ATIVO'`
- `coalesce(inicio_em, registrado_em) <= ref`
- `fim_em IS NULL OR fim_em > ref`
- o código normalizado (maiúsculas, sem ponto, hífen ou espaço) **começa com**
  `fator_codigo_clinico.prefixo` do mesmo `sistema`.
  Ex.: `E11.9` → `E119` casa com o prefixo `E11` → fator `DM`.

Quando um fator é usado numa regra, a **evidência** é a data mais recente
entre as fontes que o ativaram (`achado.inicio_em` ou a data do problema), e o
`contato_id` do achado, quando houver.

---

## 3. Avaliação de uma condição (`regra_condicao`)

Janela: quando `janela_horas` está preenchido, só entram dados com data em
`[ref - janela_horas, ref]`. Medições com `invalidada = true` nunca entram.
Medições usam `medido_em`; eventos, `ocorrido_em`.

Comparação: `operador` aplicado entre o valor apurado e `v1`; `ENTRE` é
`v1 <= valor <= v2` (inclusivo). Valor apurado nulo → condição **falsa**.

| `tipo` | Valor apurado | Verdadeira quando |
|---|---|---|
| `SEMPRE` | — | sempre (piso da dimensão, ex.: "Leve") |
| `FATOR` | fatores ativos | `fator` ativo, ou qualquer fator do `grupo_fator` ativo |
| `CONTAGEM_FATORES` | nº de fatores **distintos** ativos do `grupo_fator` | comparação |
| `MEDICAO` + `ULTIMA` | leitura mais recente na janela | comparação |
| `MEDICAO` + `MEDIA_ULTIMAS` | média das `n_leituras` mais recentes na janela (se houver menos, média das existentes) | comparação |
| `MEDICAO` + `PIOR` | operador `>`/`>=`: **maior** valor na janela; `<`/`<=`: **menor** valor | comparação |
| `VARIACAO_MEDICAO` | ver abaixo | comparação |
| `IDADE` | anos completos em `ref::date` | comparação |
| `EVENTO` | nº de `evento_assistencial` do tipo na janela | comparação |
| `ADESAO` | % da última avaliação de orientações (seção 7) | comparação; sem avaliação → falsa |

Se `negar = true`, o resultado é invertido e a condição não fornece evidência.

**`VARIACAO_MEDICAO`**
1. `ultima` = leitura mais recente na janela.
2. `referencia` = entre as leituras da janela **anteriores** a `ultima`: o
   maior valor (`QUEDA`) ou o menor valor (`AUMENTO`).
3. `variacao` = `referencia - ultima` (`QUEDA`) ou `ultima - referencia`
   (`AUMENTO`).
4. `unidade = 'PCT'`: `variacao / referencia × 100`. `ABS`: na unidade da medição.
5. Sem `ultima` ou sem `referencia` (ou referência zero) → falsa.

Ex.: TB "emagrecimento > 10%" = `PESO`, `QUEDA`, `PCT`, janela 180 dias, `> 10`.

**Evidência** de cada condição: data do dado que a tornou verdadeira (a
leitura usada, o achado, o último evento, o contato da avaliação de adesão) e
o `contato_id`, quando o dado veio de um contato. Ela é usada nos alertas
(seção 6) e no `detalhe`.

---

## 4. Da condição ao escore

1. **Regra** atendida = **todas** as suas condições verdadeiras (E).
2. **Critério** atendido = **alguma** de suas regras atendida (OU). O mesmo vale
   para **gatilho**.
3. Em cada par (`dimensao`, `grupo`), **conta só o critério atendido de maior
   `pontos`**.
   - A, B, C e D têm um grupo cada: vale o nível mais grave (item 6.2).
   - Em E cada fator customizável tem seu grupo (`E_IDADE`, `E_PSICOLOGICO`,
     `E_HEARTS`...): os grupos **se somam**.
   - Empate de pontos no grupo: o de evidência mais recente, depois o menor `id`.
4. `pontos_X` = soma dos critérios que contam na dimensão X (0 se nenhum).
5. `escore = pontos_a + pontos_b + pontos_c + pontos_d + pontos_e`.
6. `nivel_criticidade` = `nivel` do critério de A que contou.
7. `alerta_vital` = `pontos_a >= {PONTOS_ALERTA_VITAL}` (6).
8. `prioridade`:
   - se algum gatilho com `efeito = 'PRIORIDADE_ALTA'` está ativo →
     `ALTA` e `prioridade_forcada = true` (ex.: faltoso de TDO na TB);
   - senão, a faixa de `faixa_prioridade` com
     `escore_min <= escore <= coalesce(escore_max, ∞)`.
   - `alerta_vital` **não** muda a faixa: um cidadão com A = 6 e escore 8 é
     MODERADA, mas tem alerta de 24 h.
9. `modalidade` = `faixa_prioridade.modalidade`. O 1º contato é sempre
   síncrono, mesmo em BAIXA (tratado na agenda, seção 8).
10. `adesao_pct` = valor da seção 7 (nulo antes da 1ª avaliação).

A dimensão D só pontua a partir do 2º contato porque `ADESAO` é falsa enquanto
não houver orientação avaliada.

### Gravação do histórico

- Calcular a **assinatura** do resultado:
  `md5(pontos_a|pontos_b|pontos_c|pontos_d|pontos_e|escore|prioridade|prioridade_forcada|alerta_vital|ids dos critérios atendidos (ordenados)|ids dos gatilhos ativos (ordenados))`.
- Se não há classificação atual ou a assinatura mudou: `INSERT` em
  `classificacao` e `UPDATE acompanhamento SET classificacao_atual_id`.
  Caso contrário, não grava (o histórico só registra mudanças).
- Em seguida, processar alertas (seção 6) comparando com a classificação
  **anterior**.
- Fazer tudo na mesma transação, com `SELECT ... FOR UPDATE` no
  acompanhamento, para dois recálculos simultâneos não gravarem em dobro.

### Formato sugerido de `classificacao.detalhe`

```json
{
  "criterios": [
    { "id": 2, "dimensao": "A", "grupo": "A", "nivel": "Moderado", "pontos": 2,
      "conta": true,
      "descricao": "Estágio 2 (média das 3 últimas: PAS >= 160 ...)",
      "motivos": ["PAS (média das 3 últimas) = 165.0 [>= 160]"],
      "evidencia_em": "2026-12-10T08:30:00-04:00", "evidencia_contato": 9002 },
    { "id": 1, "dimensao": "A", "grupo": "A", "nivel": "Leve", "pontos": 1,
      "conta": false, "motivos": ["piso da dimensão"], "...": "..." }
  ],
  "gatilhos": [
    { "id": 1, "codigo": "HIPERDIA_160_100", "efeito": "NAVEGACAO_APS",
      "prazo_horas": 72, "linha_destino": null,
      "motivos": ["PAS (média das 3 últimas) = 165.0 [>= 160]"],
      "evidencia_em": "2026-12-10T08:30:00-04:00", "evidencia_contato": 9002 }
  ],
  "adesao_pct": 60.0,
  "assinatura": "f09d49e5235cda6b01f0f7b0593c060f"
}
```

`criterios` traz **todos** os critérios atendidos; `conta` indica os que
entraram no escore. É o que explica ao profissional por que o cidadão está
naquela prioridade.

---

## 5. Exemplo completo (matriz HAS)

Cidadã de 64 anos em acompanhamento de HAS. No PEC: `I10`, `E11.9` e `P76`
(CIAP-2, depressão). No 1º contato informou dificuldade de transporte e
recebeu 5 orientações; no 2º contato cumpriu 3 delas. PAS: 158, 166 e 171 mmHg.

| Dimensão | Critério que conta | Por quê | Pontos |
|---|---|---|---|
| A | Moderado | média das 3 últimas PAS = 165 ≥ 160 | 2 |
| B | Mais de 1 doença crônica ou complicações | `E11.9` → DM ∈ `LISTA_B_HAS` | 3 |
| C | Barreiras moderadas | `DIFICULDADE_TRANSPORTE` ∈ `BARREIRA_MODERADA` | 2 |
| D | Adesão parcial | 3/5 = 60% (50–79%) | 2 |
| E | Idade ≥ 60 (+2) e fatores psicológicos (+2) | 64 anos; `P76` → DEPRESSAO | 4 |
| | | **Escore** | **13 → ALTA** |

Resultado:
- alerta `ESCORE_ALTO` (contato em 72 h). Como os dados vieram de um contato
  síncrono com sucesso, ele nasce `RESOLVIDO` ("Identificado durante contato
  síncrono");
- alerta `GATILHO` `HIPERDIA_160_100` (navegação à APS em 72 h) para a
  supervisão, com `exige_contato = false`.

Este caso foi conferido contra o protótipo de referência (seção 10).

---

## 6. Alertas

### 6.1 Abertura a cada classificação

| Tipo | Quando abrir | Prazo | `exige_contato` |
|---|---|---|---|
| `CRITICIDADE_VITAL` | `alerta_vital` | `{PRAZO_ALERTA_VITAL_HORAS}` (24 h) | sim |
| `ESCORE_ALTO` | prioridade passou a `ALTA` (antes não era, ou é a 1ª classificação) **e** não há `alerta_vital` | `{PRAZO_ESCORE_ALTO_HORAS}` (72 h) | sim |
| `GATILHO` | para cada gatilho ativo, exceto `PRIORIDADE_ALTA` | `gatilho.prazo_horas` ou `{PRAZO_ALERTA_VITAL_HORAS}` | só se `efeito = 'ALERTA_24H'` |

- `prazo_em = criado_em + prazo`.
- `evidencia_ate` = evidência mais recente que sustentou o alerta: para
  `CRITICIDADE_VITAL`, a do critério de A com pontos ≥ 6; para `GATILHO`, a do
  gatilho. `ESCORE_ALTO` não usa evidência e abre só na transição.
- `ROTEAMENTO`: acrescentar à descrição "→ avaliar inclusão na linha
  `linha_destino`". A inclusão na outra linha é decisão da supervisão
  (`acompanhamento.origem = 'ROTEAMENTO'`, `chamado_origem_id`).
- `NAVEGACAO_APS` e `ROTEAMENTO` vão para o painel da supervisão, **não** furam
  a fila do operador.

### 6.2 Sem duplicar

O índice `alerta_um_pendente` garante **no máximo um** alerta `ABERTO` ou
`CONTATADO` por (acompanhamento, tipo, gatilho). Ao tentar abrir:

1. **Já existe pendente** do mesmo tipo/gatilho:
   - se a nova evidência é mais recente que `evidencia_ate`:
     - se o pendente está `CONTATADO`, `exige_contato = true` e o dado novo
       **não** veio de contato síncrono com sucesso, o pendente vira
       `RESOLVIDO` ("Substituído por alerta com dado mais recente") e abre-se
       um novo;
     - senão, só atualizar `evidencia_ate`;
   - caso contrário, não fazer nada.
2. **Não existe pendente** mas já houve alertas desse tipo/gatilho:
   - sem evidência (ex.: `ESCORE_ALTO`): abrir só na transição (o item não
     estava ativo na classificação anterior);
   - com evidência ≤ maior `evidencia_ate` já registrado: não abrir (o mesmo
     dado nunca gera dois alertas).
3. **Dado coletado durante contato síncrono com sucesso**
   (`evidencia_contato` aponta para um contato `SINCRONO` com `sucesso`) e
   `exige_contato = true`: o profissional já estava com o cidadão, então o
   alerta nasce `CONTATADO` (com `contatado_em` e `contato_id`), e
   `ESCORE_ALTO` já nasce `RESOLVIDO`.

### 6.3 Encerramento automático a cada classificação

- deixou de haver `alerta_vital`: `CRITICIDADE_VITAL` em `CONTATADO` →
  `RESOLVIDO` ("Criticidade normalizada após o contato"). Se ainda está
  `ABERTO`, o contato continua devido;
- prioridade deixou de ser `ALTA`: `ESCORE_ALTO` em `ABERTO` → `CANCELADO`
  ("Prioridade deixou de ser ALTA antes do contato");
- gatilho deixou de estar ativo: `GATILHO` em `CONTATADO` → `RESOLVIDO`
  ("Condição normalizada após o contato").

### 6.4 Ao registrar um contato

- **Com sucesso**:
  - `PERDA_SEGUIMENTO` pendente → `RESOLVIDO` ("Contato restabelecido");
  - se `SINCRONO`: todo alerta `ABERTO` com `exige_contato` do cidadão (ou só
    do acompanhamento, se o contato tiver `acompanhamento_id`) → prazo cumprido:
    `ESCORE_ALTO` vira `RESOLVIDO`; os demais viram `CONTATADO` e aguardam a
    conduta da supervisão (`conduta`, `resolvido_em`).
- **Sem sucesso**: contar as tentativas sem sucesso desde o último contato com
  sucesso (do acompanhamento ou gerais). Ao atingir
  `{TENTATIVAS_PERDA_SEGUIMENTO}` (3), abrir `PERDA_SEGUIMENTO`
  (`exige_contato = false`, prazo `{PRAZO_PERDA_SEGUIMENTO_HORAS}`): a
  supervisão decide busca ativa (UBS/ACS) ou encerramento (11.2).

### 6.5 Ao encerrar o acompanhamento

- exigir `desfecho` e `encerrado_em` (o banco recusa sem eles);
- alertas pendentes → `CANCELADO` ("Acompanhamento encerrado: desfecho");
- `RECUSA` → preencher `cidadao.recusa_tcle_em`; `OBITO` →
  `cidadao.obito_em`.

---

## 7. Adesão (seção 9.1)

- Orientações são dadas num contato (`orientacao.contato_id`) e avaliadas
  num contato seguinte (`avaliada_contato_id`, `status` `CUMPRIDA` ou
  `NAO_CUMPRIDA`).
- Para um acompanhamento, considerar o **contato mais recente** (até `ref`)
  que avaliou orientações daquele acompanhamento ou gerais
  (`acompanhamento_id IS NULL`).
- `adesao_pct = cumpridas ÷ avaliadas nesse contato × 100`, 1 casa decimal.
- Mapeamento (catálogo): ≥ 80% → D = 0; 50–79% → 2; < 50% → 4.
  `AUTOCUIDADO_COMPROMETIDO` (seção 13) também leva D a 4.

---

## 8. Agenda e fila do operador (itens 6.4 a 6.6)

### 8.1 Situação de cada acompanhamento ativo

Contatos considerados: do acompanhamento ou gerais
(`contato.acompanhamento_id IS NULL`). Classificar na **primeira** categoria
que se aplicar:

| Categoria | Condição | Devido (síncrono) em |
|---|---|---|
| `ALERTA` | há alerta `ABERTO` com `exige_contato` | `prazo_em` do mais urgente |
| `TENTATIVA` | a última tentativa síncrona sem sucesso é posterior ao último síncrono com sucesso | tentativa + `{RETENTATIVA_HORAS}` |
| `NOVO` | nunca houve contato síncrono com sucesso | `incluido_em` |
| `RECLASSIFICADO` | `faixa.ordem` atual > `ordem` da prioridade vigente no último síncrono | `calculada_em` da classificação atual |
| `REAVALIACAO` | prioridade `BAIXA` | último síncrono + `reavaliacao_sincrona_dias` (90) |
| `ACOMPANHAMENTO` | demais (MODERADA/ALTA) | último síncrono + `coalesce(intervalo_pactuado_dias, faixa.intervalo_padrao_dias, {INTERVALO_SEM_MATRIZ_DIAS})` |

Linhas sem matriz (sífilis, hanseníase, HPV) não têm classificação: usam
`intervalo_pactuado_dias` ou `{INTERVALO_SEM_MATRIZ_DIAS}`.

**Automonitoramento (assíncrono)**: prioridade `BAIXA` após o 1º síncrono.
Próximo questionário em `max(último síncrono, último assíncrono)` + 7, 15 ou
30 dias para 4, 2 ou 1 questionário(s) por mês
(`acompanhamento.questionarios_por_mes`, padrão
`{QUESTIONARIOS_POR_MES_PADRAO}`).

### 8.2 Fila do dia (capacidade N)

1. Candidatos: todo acompanhamento em `ALERTA` (vencido ou não) e os demais
   com devido síncrono até o fim do dia.
2. **Um cidadão aparece uma só vez**: o contato cobre todas as suas linhas.
   Fica a linha mais urgente: alerta, prazo do alerta, maior escore, devido
   mais antigo.
3. **Alertas entram primeiro**, todos, mesmo que excedam N.
4. Capacidade restante `R = max(N − alertas, 0)`, dividida em cotas:
   `NOVO` `{FILA_PCT_NOVOS}` 30%, `ACOMPANHAMENTO` 30%, `REAVALIACAO` 25%,
   `TENTATIVA` 10% (arredondando para baixo); `RECLASSIFICADO` recebe o
   restante (no mínimo 5%).
5. Dentro de cada categoria: maior escore primeiro, depois devido mais antigo.
6. Vagas não usadas por uma categoria vão aos demais candidatos, por escore.
7. Ordem final: alertas (por prazo), depois os demais (escore, devido).

### 8.3 Painéis sugeridos

- **Supervisão**: alertas `ABERTO`/`CONTATADO`, com atraso
  (`ABERTO` e `prazo_em < now()`) e `exige_contato`.
- **Indicador 5 (cap. 13), contato no prazo**: por mês e tipo, entre alertas
  com `exige_contato` não cancelados, % com `contatado_em <= prazo_em`. Não
  contar os que ainda estão dentro do prazo.
- **Explicação ao profissional**: `classificacao.detalhe` da classificação
  atual (critérios com `conta = true` e gatilhos).

---

## 9. Validações de entrada (aplicação)

| Regra | Onde |
|---|---|
| Medição fora de `[minimo_plausivel, maximo_plausivel]` do tipo: recusar | `medicao` |
| Medição com `medido_em` no futuro (tolerância de 10 min): recusar | `medicao` |
| Não incluir acompanhamento se o cidadão tem `recusa_tcle_em` ou `obito_em` (protocolo 5.5) | `acompanhamento` |
| Correção de medição: `invalidada = true` e nova linha (não apagar) | `medicao` |
| Encerrar achado com `fim_em` em vez de apagar | `achado` |

Já garantido pelo banco: um acompanhamento ativo por cidadão e linha; uma
matriz ativa por linha; um alerta pendente por tipo/gatilho; desfecho e data
ao encerrar; escore = soma das dimensões; coerência dos campos de cada tipo de
condição; domínios (status, modalidade, canal, origem...).

---

## 10. Protótipo de referência

Esta especificação foi validada num protótipo em PL/pgSQL (funções e gatilhos
de banco, fila e 79 testes de cenário), guardado no histórico do branch no
commit `a22a8c8` ("Protótipo do motor de priorização do telemonitoramento
(referência)"). Ele não faz parte da entrega, mas serve para conferir
resultados durante a implementação:

```bash
git show a22a8c8:telemonitoramento-db/sql/02_motor.sql
```
