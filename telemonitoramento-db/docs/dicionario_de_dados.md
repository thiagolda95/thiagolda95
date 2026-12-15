# Dicionário de dados · schema `telemon`

Gerado a partir do próprio banco (`COMMENT ON` e restrições de `sql/01_estrutura.sql`). No psql, `\d+ telemon.<tabela>` mostra o mesmo conteúdo.

Linhas = registros carregados por `sql/02_catalogo.sql`.

- **Catálogo / parametrização**: [`parametro`](#parametro), [`linha_cuidado`](#linha_cuidado), [`matriz`](#matriz), [`faixa_prioridade`](#faixa_prioridade), [`tipo_medicao`](#tipo_medicao), [`tipo_evento`](#tipo_evento), [`fator`](#fator), [`grupo_fator`](#grupo_fator), [`fator_codigo_clinico`](#fator_codigo_clinico), [`criterio`](#criterio), [`gatilho`](#gatilho), [`regra`](#regra), [`regra_condicao`](#regra_condicao)
- **Dados operacionais**: [`unidade_saude`](#unidade_saude), [`cidadao`](#cidadao), [`problema_condicao`](#problema_condicao), [`acompanhamento`](#acompanhamento), [`contato`](#contato), [`medicao`](#medicao), [`achado`](#achado), [`evento_assistencial`](#evento_assistencial), [`orientacao`](#orientacao)
- **Resultado da classificação**: [`classificacao`](#classificacao), [`alerta`](#alerta)
- **Visão de consulta**: [`vw_matriz_regras`](#vw_matriz_regras)

## Catálogo / parametrização

### parametro

Parâmetros numéricos globais: prazos, corte de alerta vital, tentativas, cotas da fila (itens 6.3, 6.6 e 11.2) · **13 linhas no catálogo**

| Coluna | Tipo | Obrigatória | Padrão | Descrição |
|---|---|---|---|---|
| `chave` | text | sim |  | Identificador do parâmetro, ex.: PRAZO_ALERTA_VITAL_HORAS |
| `valor` | numeric | sim |  |  |
| `descricao` | text | sim |  |  |

Chaves e restrições:

- PK: `PRIMARY KEY (chave)`

### linha_cuidado

Linhas de cuidado do telemonitoramento (HAS, DM, PNAR, TB, COVID e as sem matriz) · **8 linhas no catálogo**

| Coluna | Tipo | Obrigatória | Padrão | Descrição |
|---|---|---|---|---|
| `codigo` | text | sim |  |  |
| `nome` | text | sim |  |  |
| `possui_matriz` | boolean | sim | true | false = sem matriz de priorização (sífilis na gestação, hanseníase, HPV): cadência por parâmetro ou pactuação |

Chaves e restrições:

- PK: `PRIMARY KEY (codigo)`

### matriz

Versão da matriz de priorização de uma linha de cuidado. Nova versão = nova linha; a anterior fica inativa e continua referenciada pelo histórico · **5 linhas no catálogo**

| Coluna | Tipo | Obrigatória | Padrão | Descrição |
|---|---|---|---|---|
| `id` | integer | sim | serial |  |
| `linha_cuidado` | text | sim |  |  |
| `versao` | text | sim |  |  |
| `vigente_desde` | date | sim |  |  |
| `ativa` | boolean | sim | true | Apenas uma matriz ativa por linha de cuidado (índice matriz_uma_ativa_por_linha) |
| `observacao` | text |  |  |  |

Chaves e restrições:

- PK: `PRIMARY KEY (id)`
- FK: `FOREIGN KEY (linha_cuidado) REFERENCES linha_cuidado(codigo)`
- Único: `UNIQUE (linha_cuidado, versao)`
- Índice único: `matriz (linha_cuidado) WHERE ativa`

### faixa_prioridade

Faixas de prioridade pelo escore total (item 6.3) e a modalidade de contato que cada uma implica (6.4 e 6.5) · **3 linhas no catálogo**

| Coluna | Tipo | Obrigatória | Padrão | Descrição |
|---|---|---|---|---|
| `prioridade` | text | sim |  |  |
| `ordem` | integer | sim |  | 1 = menos grave. Usada para saber se a prioridade piorou (reclassificado) |
| `escore_min` | integer | sim |  |  |
| `escore_max` | integer |  |  | NULL = sem teto |
| `modalidade` | text | sim |  |  |
| `intervalo_padrao_dias` | integer | sim |  | Cadência de contato quando nada foi pactuado no acompanhamento |
| `reavaliacao_sincrona_dias` | integer |  |  | BAIXA: reavaliação síncrona trimestral, mesmo em automonitoramento |
| `descricao` | text | sim |  |  |

Chaves e restrições:

- PK: `PRIMARY KEY (prioridade)`
- Único: `UNIQUE (ordem)`
- Check: `CHECK (((escore_max IS NULL) OR (escore_max >= escore_min)))`
- Check: `CHECK ((intervalo_padrao_dias > 0))`
- Check: `CHECK ((modalidade IN ('SINCRONO', 'ASSINCRONO')))`
- Check: `CHECK ((prioridade IN ('BAIXA', 'MODERADA', 'ALTA')))`
- Check: `CHECK ((reavaliacao_sincrona_dias > 0))`

### tipo_medicao

Tipos de medição aceitos (PA, glicemia, SpO2, peso...) · **12 linhas no catálogo**

| Coluna | Tipo | Obrigatória | Padrão | Descrição |
|---|---|---|---|---|
| `codigo` | text | sim |  |  |
| `nome` | text | sim |  |  |
| `unidade` | text | sim |  |  |
| `minimo_plausivel` | numeric | sim |  | Abaixo disto o valor é erro de digitação e deve ser recusado na entrada |
| `maximo_plausivel` | numeric | sim |  | Acima disto o valor é erro de digitação e deve ser recusado na entrada |

Chaves e restrições:

- PK: `PRIMARY KEY (codigo)`
- Check: `CHECK ((maximo_plausivel > minimo_plausivel))`

### tipo_evento

Eventos assistenciais contados em janelas de tempo (urgência, internação), dimensão B · **2 linhas no catálogo**

| Coluna | Tipo | Obrigatória | Padrão | Descrição |
|---|---|---|---|---|
| `codigo` | text | sim |  |  |
| `nome` | text | sim |  |  |

Chaves e restrições:

- PK: `PRIMARY KEY (codigo)`

### fator

Tudo o que é presente/ausente para a matriz: sintomas, sinais, comorbidades, complicações, tratamentos, barreiras sociais, fatores psicológicos, gestação, processo (faltoso de TDO) · **107 linhas no catálogo**

| Coluna | Tipo | Obrigatória | Padrão | Descrição |
|---|---|---|---|---|
| `codigo` | text | sim |  |  |
| `nome` | text | sim |  |  |
| `tipo` | text | sim |  |  |
| `validade_dias` | integer |  |  | Por quantos dias um achado deste fator vale sem ser encerrado. NULL = vale até ser encerrado (fim_em) |
| `fonte` | text |  |  | Onde o dado costuma ser coletado (PEC, seção do SIT, GAL...) |

Chaves e restrições:

- PK: `PRIMARY KEY (codigo)`
- Check: `CHECK ((tipo IN ('SINTOMA', 'SINAL', 'CONDICAO', 'COMPLICACAO', 'TRATAMENTO', 'SOCIAL', 'COMPORTAMENTAL', 'PSICOLOGICO', 'GESTACAO', 'RISCO_CV', 'PROCESSO')))`
- Check: `CHECK ((validade_dias > 0))`

### grupo_fator

Agrupamentos de fatores usados pelas regras (ex.: LISTA_B_HAS, BARREIRA_GRAVE, ALARME_HAS). Um fator pode estar em vários grupos · **127 linhas no catálogo**

| Coluna | Tipo | Obrigatória | Padrão | Descrição |
|---|---|---|---|---|
| `grupo` | text | sim |  |  |
| `fator` | text | sim |  |  |

Chaves e restrições:

- PK: `PRIMARY KEY (grupo, fator)`
- FK: `FOREIGN KEY (fator) REFERENCES fator(codigo) ON DELETE CASCADE`

### fator_codigo_clinico

Tradução dos Problemas e Condições do PEC (CID-10 / CIAP-2) em fatores · **138 linhas no catálogo**

| Coluna | Tipo | Obrigatória | Padrão | Descrição |
|---|---|---|---|---|
| `sistema` | text | sim |  |  |
| `prefixo` | text | sim |  | Código sem ponto, em maiúsculas. Casa por prefixo: I10 casa com I10, I10.0 e I100 |
| `fator` | text | sim |  |  |

Chaves e restrições:

- PK: `PRIMARY KEY (sistema, prefixo, fator)`
- FK: `FOREIGN KEY (fator) REFERENCES fator(codigo) ON DELETE CASCADE`
- Check: `CHECK ((prefixo ~ '^[A-Z0-9]+$'))`
- Check: `CHECK ((sistema IN ('CID10', 'CIAP2')))`

### criterio

Uma linha das tabelas da matriz: dimensão, nível e pontos. Atendido quando ao menos uma de suas regras é verdadeira · **69 linhas no catálogo**

| Coluna | Tipo | Obrigatória | Padrão | Descrição |
|---|---|---|---|---|
| `id` | integer | sim | serial |  |
| `matriz_id` | integer | sim |  |  |
| `dimensao` | character(1) | sim |  | A criticidade clínica · B vulnerabilidade clínica · C barreiras e fragilidade · D adesão · E fatores customizáveis |
| `grupo` | text | sim |  | Pontos da dimensão = soma, entre grupos, do maior ponto atendido em cada grupo. A a D usam um grupo só (vale o nível mais grave); em E cada fator tem o seu grupo (os fatores se somam) |
| `nivel` | text | sim |  | Nome do nível (Leve, Moderado, Grave, Crítico...). Em A, é o nível de criticidade exibido |
| `pontos` | integer | sim |  |  |
| `descricao` | text | sim |  |  |

Chaves e restrições:

- PK: `PRIMARY KEY (id)`
- FK: `FOREIGN KEY (matriz_id) REFERENCES matriz(id) ON DELETE CASCADE`
- Check: `CHECK ((dimensao IN ('A'::bpchar, 'B'::bpchar, 'C'::bpchar, 'D'::bpchar, 'E'::bpchar)))`
- Check: `CHECK ((pontos >= 0))`

### gatilho

Regras da linha de cuidado que NÃO somam pontos, mas geram uma ação (item 6.3 e capítulo 8) · **7 linhas no catálogo**

| Coluna | Tipo | Obrigatória | Padrão | Descrição |
|---|---|---|---|---|
| `id` | integer | sim | serial |  |
| `matriz_id` | integer | sim |  |  |
| `codigo` | text | sim |  |  |
| `descricao` | text | sim |  |  |
| `efeito` | text | sim |  | ALERTA_24H: contato e supervisão no prazo · NAVEGACAO_APS: navegação à APS no prazo (supervisão) · PRIORIDADE_ALTA: força prioridade ALTA · ROTEAMENTO: indica outra linha de cuidado |
| `prazo_horas` | integer |  |  | Prazo da ação. NULL = usa o parâmetro PRAZO_ALERTA_VITAL_HORAS (ou PRAZO_ESCORE_ALTO_HORAS para PRIORIDADE_ALTA) |
| `linha_destino` | text |  |  | Obrigatória para ROTEAMENTO (ex.: gestante com HAS/DM -> PNAR) |

Chaves e restrições:

- PK: `PRIMARY KEY (id)`
- FK: `FOREIGN KEY (linha_destino) REFERENCES linha_cuidado(codigo)`
- FK: `FOREIGN KEY (matriz_id) REFERENCES matriz(id) ON DELETE CASCADE`
- Único: `UNIQUE (matriz_id, codigo)`
- Check: `CHECK (((efeito <> 'ROTEAMENTO') OR (linha_destino IS NOT NULL)))`
- Check: `CHECK ((efeito IN ('ALERTA_24H', 'NAVEGACAO_APS', 'PRIORIDADE_ALTA', 'ROTEAMENTO')))`
- Check: `CHECK ((prazo_horas > 0))`

### regra

Conjunto de condições ligadas por E. As várias regras de um mesmo critério ou gatilho se ligam por OU · **131 linhas no catálogo**

| Coluna | Tipo | Obrigatória | Padrão | Descrição |
|---|---|---|---|---|
| `id` | integer | sim | serial |  |
| `criterio_id` | integer |  |  | Preencher exatamente um entre criterio_id e gatilho_id |
| `gatilho_id` | integer |  |  |  |
| `descricao` | text |  |  | Leitura humana das condições (não é interpretada) |

Chaves e restrições:

- PK: `PRIMARY KEY (id)`
- FK: `FOREIGN KEY (criterio_id) REFERENCES criterio(id) ON DELETE CASCADE`
- FK: `FOREIGN KEY (gatilho_id) REFERENCES gatilho(id) ON DELETE CASCADE`
- Check: `CHECK ((num_nonnulls(criterio_id, gatilho_id) = 1))`

### regra_condicao

Condição atômica de uma regra. A semântica de cada tipo está em docs/especificacao_do_motor.md · **143 linhas no catálogo**

| Coluna | Tipo | Obrigatória | Padrão | Descrição |
|---|---|---|---|---|
| `id` | integer | sim | serial |  |
| `regra_id` | integer | sim |  |  |
| `tipo` | text | sim |  | SEMPRE · FATOR · CONTAGEM_FATORES · MEDICAO · VARIACAO_MEDICAO · IDADE · EVENTO · ADESAO |
| `fator` | text |  |  | FATOR: o fator exigido (ou use grupo_fator) |
| `grupo_fator` | text |  |  | FATOR: qualquer fator do grupo ativo · CONTAGEM_FATORES: grupo cujos fatores ativos são contados |
| `medicao` | text |  |  |  |
| `agregacao` | text |  |  | MEDICAO: ULTIMA (leitura mais recente) · MEDIA_ULTIMAS (média das n_leituras mais recentes) · PIOR (maior valor para > e >=, menor para < e <=, na janela) |
| `n_leituras` | integer |  |  |  |
| `janela_horas` | integer |  |  | Só considera dados com data dentro das últimas janela_horas antes do cálculo |
| `evento` | text |  |  |  |
| `direcao` | text |  |  | VARIACAO_MEDICAO: QUEDA (referência = maior valor anterior na janela) ou AUMENTO (referência = menor valor anterior) |
| `unidade` | text |  |  | VARIACAO_MEDICAO: PCT (% da referência) ou ABS (mesma unidade da medição) |
| `operador` | text |  |  | Comparação do valor apurado com v1 (ENTRE: v1 a v2, inclusive) |
| `v1` | numeric |  |  |  |
| `v2` | numeric |  |  |  |
| `negar` | boolean | sim | false | Inverte o resultado da condição |

Chaves e restrições:

- PK: `PRIMARY KEY (id)`
- FK: `FOREIGN KEY (evento) REFERENCES tipo_evento(codigo)`
- FK: `FOREIGN KEY (fator) REFERENCES fator(codigo)`
- FK: `FOREIGN KEY (medicao) REFERENCES tipo_medicao(codigo)`
- FK: `FOREIGN KEY (regra_id) REFERENCES regra(id) ON DELETE CASCADE`
- Check: `CHECK ((agregacao IN ('ULTIMA', 'MEDIA_ULTIMAS', 'PIOR')))`
- Check: `CHECK (((tipo <> 'FATOR') OR (num_nonnulls(fator, grupo_fator) = 1)))`
- Check: `CHECK (((tipo <> 'CONTAGEM_FATORES') OR ((grupo_fator IS NOT NULL) AND (operador IS NOT NULL))))`
- Check: `CHECK (((operador IS DISTINCT FROM 'ENTRE') OR (v2 IS NOT NULL)))`
- Check: `CHECK (((tipo <> 'MEDICAO') OR ((medicao IS NOT NULL) AND (agregacao IS NOT NULL) AND (operador IS NOT NULL))))`
- Check: `CHECK (((tipo <> 'MEDICAO') OR (agregacao <> 'PIOR') OR ((janela_horas IS NOT NULL) AND (operador IN ('>', '>=', '<', '<=')))))`
- Check: `CHECK (((tipo <> 'MEDICAO') OR (agregacao <> 'MEDIA_ULTIMAS') OR (n_leituras IS NOT NULL)))`
- Check: `CHECK (((tipo <> 'VARIACAO_MEDICAO') OR ((medicao IS NOT NULL) AND (direcao IS NOT NULL) AND (unidade IS NOT NULL) AND (janela_horas IS NOT NULL) AND (operador IS NOT NULL))))`
- Check: `CHECK (((tipo <> 'IDADE') OR (operador IS NOT NULL)))`
- Check: `CHECK (((tipo <> 'EVENTO') OR ((evento IS NOT NULL) AND (janela_horas IS NOT NULL) AND (operador IS NOT NULL))))`
- Check: `CHECK (((tipo <> 'ADESAO') OR (operador IS NOT NULL)))`
- Check: `CHECK (((operador IS NULL) OR (v1 IS NOT NULL)))`
- Check: `CHECK ((direcao IN ('QUEDA', 'AUMENTO')))`
- Check: `CHECK ((janela_horas > 0))`
- Check: `CHECK ((n_leituras > 0))`
- Check: `CHECK ((operador IN ('>', '>=', '<', '<=', '=', 'ENTRE')))`
- Check: `CHECK ((tipo IN ('SEMPRE', 'FATOR', 'CONTAGEM_FATORES', 'MEDICAO', 'VARIACAO_MEDICAO', 'IDADE', 'EVENTO', 'ADESAO')))`
- Check: `CHECK ((unidade IN ('PCT', 'ABS')))`

## Dados operacionais

### unidade_saude

Unidades de saúde de referência do cidadão

| Coluna | Tipo | Obrigatória | Padrão | Descrição |
|---|---|---|---|---|
| `cnes` | text | sim |  |  |
| `nome` | text | sim |  |  |
| `distrito` | text |  |  | Norte, Sul, Leste, Oeste, Rural |

Chaves e restrições:

- PK: `PRIMARY KEY (cnes)`

### cidadao

Cidadão telemonitorado. CNS e CPF são únicos, mas opcionais (ex.: pessoa em situação de rua sem documento)

| Coluna | Tipo | Obrigatória | Padrão | Descrição |
|---|---|---|---|---|
| `id` | bigint | sim | serial |  |
| `cns` | text |  |  |  |
| `cpf` | text |  |  |  |
| `nome` | text | sim |  |  |
| `nome_mae` | text |  |  |  |
| `data_nascimento` | date | sim |  | Base das condições de IDADE (dimensão E) |
| `sexo` | text |  |  |  |
| `telefone` | text |  |  |  |
| `email` | text |  |  |  |
| `unidade_cnes` | text |  |  |  |
| `recusa_tcle_em` | timestamp with time zone |  |  | Recusa do TCLE: impede nova inclusão em acompanhamento (protocolo 5.5) |
| `obito_em` | date |  |  | Óbito: impede nova inclusão em acompanhamento |
| `criado_em` | timestamp with time zone | sim | now() |  |

Chaves e restrições:

- PK: `PRIMARY KEY (id)`
- FK: `FOREIGN KEY (unidade_cnes) REFERENCES unidade_saude(cnes)`
- Único: `UNIQUE (cns)`
- Único: `UNIQUE (cpf)`

### problema_condicao

Espelho da lista de Problemas e Condições do PEC (CID-10 / CIAP-2). Vira fator via fator_codigo_clinico

| Coluna | Tipo | Obrigatória | Padrão | Descrição |
|---|---|---|---|---|
| `id` | bigint | sim | serial |  |
| `cidadao_id` | bigint | sim |  |  |
| `sistema` | text | sim |  |  |
| `codigo` | text | sim |  | Código como veio do PEC (com ou sem ponto) |
| `situacao` | text | sim | 'ATIVO'::text |  |
| `inicio_em` | timestamp with time zone |  |  | NULL = considerar registrado_em |
| `fim_em` | timestamp with time zone |  |  |  |
| `origem` | text | sim | 'PEC'::text |  |
| `registrado_em` | timestamp with time zone | sim | now() |  |

Chaves e restrições:

- PK: `PRIMARY KEY (id)`
- FK: `FOREIGN KEY (cidadao_id) REFERENCES cidadao(id) ON DELETE CASCADE`
- Check: `CHECK (((fim_em IS NULL) OR (inicio_em IS NULL) OR (fim_em >= inicio_em)))`
- Check: `CHECK ((sistema IN ('CID10', 'CIAP2')))`
- Check: `CHECK ((situacao IN ('ATIVO', 'RESOLVIDO')))`

### acompanhamento

O "chamado" do SIT: um cidadão numa linha de cuidado, da inclusão ao desfecho (capítulo 11). Um só ATIVO por cidadão e linha

| Coluna | Tipo | Obrigatória | Padrão | Descrição |
|---|---|---|---|---|
| `id` | bigint | sim | serial |  |
| `cidadao_id` | bigint | sim |  |  |
| `linha_cuidado` | text | sim |  |  |
| `status` | text | sim | 'ATIVO'::text |  |
| `origem` | text | sim | 'EXTRACAO'::text | Como entrou: extração do PEC, triagem ativa, indicação do Telessaúde, retorno pós-SISREG ou roteamento de outra linha |
| `chamado_origem_id` | bigint |  |  | Acompanhamento anterior que originou este (retorno pós-exame SISREG, roteamento) |
| `incluido_em` | timestamp with time zone | sim | now() |  |
| `intervalo_pactuado_dias` | integer |  |  | Cadência de contato síncrono pactuada (semanal 7, quinzenal 15, mensal 30). NULL = intervalo padrão da faixa |
| `questionarios_por_mes` | integer |  |  | Automonitoramento (prioridade BAIXA): 4, 2 ou 1 questionário por mês. NULL = parâmetro QUESTIONARIOS_POR_MES_PADRAO |
| `desfecho` | text |  |  | Obrigatório ao encerrar (capítulo 11) |
| `encerrado_em` | timestamp with time zone |  |  |  |
| `classificacao_atual_id` | bigint |  |  | Classificação vigente (última gravada no histórico) |

Chaves e restrições:

- PK: `PRIMARY KEY (id)`
- FK: `FOREIGN KEY (chamado_origem_id) REFERENCES acompanhamento(id)`
- FK: `FOREIGN KEY (cidadao_id) REFERENCES cidadao(id) ON DELETE CASCADE`
- FK: `FOREIGN KEY (classificacao_atual_id) REFERENCES classificacao(id) DEFERRABLE INITIALLY DEFERRED`
- FK: `FOREIGN KEY (linha_cuidado) REFERENCES linha_cuidado(codigo)`
- Check: `CHECK (((status = 'ENCERRADO') = (desfecho IS NOT NULL)))`
- Check: `CHECK (((status = 'ENCERRADO') = (encerrado_em IS NOT NULL)))`
- Check: `CHECK (((encerrado_em IS NULL) OR (encerrado_em >= incluido_em)))`
- Check: `CHECK ((desfecho IN ('ALTA_APS', 'AGUARDANDO_EXAMES_SISREG', 'ENCAMINHADO_PRESENCIAL', 'RECUSA', 'FORA_DE_PERFIL', 'MUDANCA_MUNICIPIO', 'OBITO', 'PERDA_SEGUIMENTO')))`
- Check: `CHECK ((intervalo_pactuado_dias > 0))`
- Check: `CHECK ((origem IN ('EXTRACAO', 'TRIAGEM_ATIVA', 'INDICACAO_TELESSAUDE', 'RETORNO_SISREG', 'ROTEAMENTO')))`
- Check: `CHECK ((questionarios_por_mes IN (1, 2, 4)))`
- Check: `CHECK ((status IN ('ATIVO', 'ENCERRADO')))`
- Índice único: `acompanhamento (cidadao_id, linha_cuidado) WHERE (status = 'ATIVO')`

### contato

Contato (ou tentativa) com o cidadão, síncrono ou assíncrono

| Coluna | Tipo | Obrigatória | Padrão | Descrição |
|---|---|---|---|---|
| `id` | bigint | sim | serial |  |
| `cidadao_id` | bigint | sim |  |  |
| `acompanhamento_id` | bigint |  |  | NULL = o contato cobre todas as linhas ativas do cidadão (múltiplas condições, seção 9 item 3) |
| `realizado_em` | timestamp with time zone | sim |  |  |
| `modalidade` | text | sim |  | SINCRONO: ligação/vídeo/presencial com o profissional · ASSINCRONO: questionário de automonitoramento, mensagem |
| `canal` | text | sim |  | tipoParticipacaoCidadao do PEC (seção 3.1) |
| `sucesso` | boolean | sim |  | false = tentativa sem sucesso (conta para perda de seguimento, 11.2) |
| `profissional` | text |  |  |  |
| `observacao` | text |  |  |  |
| `registrado_em` | timestamp with time zone | sim | now() |  |

Chaves e restrições:

- PK: `PRIMARY KEY (id)`
- FK: `FOREIGN KEY (acompanhamento_id) REFERENCES acompanhamento(id)`
- FK: `FOREIGN KEY (cidadao_id) REFERENCES cidadao(id) ON DELETE CASCADE`
- Check: `CHECK ((canal IN ('PRESENCIAL', 'CHAMADA_VIDEO', 'CHAMADA_VOZ', 'EMAIL', 'MENSAGEM', 'OUTROS', 'NAO_PARTICIPOU')))`
- Check: `CHECK ((modalidade IN ('SINCRONO', 'ASSINCRONO')))`

### medicao

Medições do cidadão (PEC, SIT, automonitoramento, MAPA, dispositivos)

| Coluna | Tipo | Obrigatória | Padrão | Descrição |
|---|---|---|---|---|
| `id` | bigint | sim | serial |  |
| `cidadao_id` | bigint | sim |  |  |
| `tipo` | text | sim |  |  |
| `valor` | numeric | sim |  |  |
| `medido_em` | timestamp with time zone | sim |  | Momento da medição (não do registro). É a data usada nas janelas das regras |
| `origem` | text | sim | 'SIT'::text |  |
| `contato_id` | bigint |  |  | Contato em que a medição foi coletada, se houver |
| `invalidada` | boolean | sim | false | Correção sem apagar histórico: medição invalidada não entra no cálculo |
| `registrado_em` | timestamp with time zone | sim | now() |  |

Chaves e restrições:

- PK: `PRIMARY KEY (id)`
- FK: `FOREIGN KEY (cidadao_id) REFERENCES cidadao(id) ON DELETE CASCADE`
- FK: `FOREIGN KEY (contato_id) REFERENCES contato(id)`
- FK: `FOREIGN KEY (tipo) REFERENCES tipo_medicao(codigo)`
- Check: `CHECK ((origem IN ('PEC', 'SIT', 'AUTOMONITORAMENTO', 'MAPAS', 'DISPOSITIVO')))`

### achado

Fator registrado diretamente para o cidadão: sintoma, sinal, barreira, uso de insulina, autocuidado comprometido...

| Coluna | Tipo | Obrigatória | Padrão | Descrição |
|---|---|---|---|---|
| `id` | bigint | sim | serial |  |
| `cidadao_id` | bigint | sim |  |  |
| `fator` | text | sim |  |  |
| `inicio_em` | timestamp with time zone | sim | now() |  |
| `fim_em` | timestamp with time zone |  |  | Encerra o achado. Sem fim_em, vale por fator.validade_dias (ou indefinidamente) |
| `origem` | text | sim | 'SIT'::text |  |
| `contato_id` | bigint |  |  |  |
| `observacao` | text |  |  |  |
| `registrado_em` | timestamp with time zone | sim | now() |  |

Chaves e restrições:

- PK: `PRIMARY KEY (id)`
- FK: `FOREIGN KEY (cidadao_id) REFERENCES cidadao(id) ON DELETE CASCADE`
- FK: `FOREIGN KEY (contato_id) REFERENCES contato(id)`
- FK: `FOREIGN KEY (fator) REFERENCES fator(codigo)`
- Check: `CHECK (((fim_em IS NULL) OR (fim_em >= inicio_em)))`

### evento_assistencial

Atendimentos de urgência e internações (SIT seção 11 / PEC), contados na dimensão B

| Coluna | Tipo | Obrigatória | Padrão | Descrição |
|---|---|---|---|---|
| `id` | bigint | sim | serial |  |
| `cidadao_id` | bigint | sim |  |  |
| `tipo` | text | sim |  |  |
| `ocorrido_em` | timestamp with time zone | sim |  |  |
| `origem` | text | sim | 'SIT'::text |  |
| `observacao` | text |  |  |  |
| `registrado_em` | timestamp with time zone | sim | now() |  |

Chaves e restrições:

- PK: `PRIMARY KEY (id)`
- FK: `FOREIGN KEY (cidadao_id) REFERENCES cidadao(id) ON DELETE CASCADE`
- FK: `FOREIGN KEY (tipo) REFERENCES tipo_evento(codigo)`

### orientacao

Orientação dada num contato e avaliada num contato seguinte. Base da adesão (seção 9.1, dimensão D)

| Coluna | Tipo | Obrigatória | Padrão | Descrição |
|---|---|---|---|---|
| `id` | bigint | sim | serial |  |
| `cidadao_id` | bigint | sim |  |  |
| `acompanhamento_id` | bigint |  |  | NULL = vale para todas as linhas do cidadão |
| `contato_id` | bigint | sim |  | Contato em que a orientação foi dada |
| `descricao` | text | sim |  |  |
| `status` | text | sim | 'PENDENTE'::text |  |
| `avaliada_contato_id` | bigint |  |  | Contato em que foi avaliada (cumprida ou não) |

Chaves e restrições:

- PK: `PRIMARY KEY (id)`
- FK: `FOREIGN KEY (acompanhamento_id) REFERENCES acompanhamento(id)`
- FK: `FOREIGN KEY (avaliada_contato_id) REFERENCES contato(id)`
- FK: `FOREIGN KEY (cidadao_id) REFERENCES cidadao(id) ON DELETE CASCADE`
- FK: `FOREIGN KEY (contato_id) REFERENCES contato(id)`
- Check: `CHECK (((status = 'PENDENTE') = (avaliada_contato_id IS NULL)))`
- Check: `CHECK ((avaliada_contato_id IS DISTINCT FROM contato_id))`
- Check: `CHECK ((status IN ('PENDENTE', 'CUMPRIDA', 'NAO_CUMPRIDA')))`

## Resultado da classificação

### classificacao

Histórico de classificações de um acompanhamento. Grava-se uma linha nova só quando o resultado muda

| Coluna | Tipo | Obrigatória | Padrão | Descrição |
|---|---|---|---|---|
| `id` | bigint | sim | serial |  |
| `acompanhamento_id` | bigint | sim |  |  |
| `matriz_id` | integer | sim |  | Versão da matriz usada no cálculo |
| `calculada_em` | timestamp with time zone | sim | now() |  |
| `motivo` | text | sim |  | O que disparou o recálculo (nova medição, contato, rotina diária...) |
| `pontos_a` | integer | sim |  |  |
| `pontos_b` | integer | sim |  |  |
| `pontos_c` | integer | sim |  |  |
| `pontos_d` | integer | sim |  |  |
| `pontos_e` | integer | sim |  |  |
| `escore` | integer | sim |  |  |
| `nivel_criticidade` | text |  |  | Nível do critério de A que contou (Leve, Moderado, Grave, Crítico) |
| `prioridade` | text | sim |  |  |
| `prioridade_forcada` | boolean | sim | false | true = prioridade ALTA imposta por gatilho PRIORIDADE_ALTA, independentemente do escore |
| `alerta_vital` | boolean | sim | false | true = pontos_a >= PONTOS_ALERTA_VITAL (criticidade 6): contato em 24 h, qualquer que seja o escore |
| `modalidade` | text | sim |  | Modalidade da faixa (o 1º contato é sempre síncrono, mesmo em BAIXA) |
| `adesao_pct` | numeric |  |  | % de orientações cumpridas na última avaliação. NULL = ainda não avaliada (1º contato) |
| `detalhe` | jsonb | sim | '{}'::jsonb | Explicação: critérios e gatilhos atendidos, com evidências e a assinatura do resultado (formato na especificação) |

Chaves e restrições:

- PK: `PRIMARY KEY (id)`
- FK: `FOREIGN KEY (acompanhamento_id) REFERENCES acompanhamento(id) ON DELETE CASCADE`
- FK: `FOREIGN KEY (matriz_id) REFERENCES matriz(id)`
- FK: `FOREIGN KEY (prioridade) REFERENCES faixa_prioridade(prioridade)`
- Check: `CHECK (((adesao_pct >= (0)::numeric) AND (adesao_pct <= (100)::numeric)))`
- Check: `CHECK ((escore = ((((pontos_a + pontos_b) + pontos_c) + pontos_d) + pontos_e)))`
- Check: `CHECK ((modalidade IN ('SINCRONO', 'ASSINCRONO')))`
- Check: `CHECK ((pontos_a >= 0))`
- Check: `CHECK ((pontos_b >= 0))`
- Check: `CHECK ((pontos_c >= 0))`
- Check: `CHECK ((pontos_d >= 0))`
- Check: `CHECK ((pontos_e >= 0))`

### alerta

Pendências com prazo (SLA) geradas pela classificação ou pelos contatos

| Coluna | Tipo | Obrigatória | Padrão | Descrição |
|---|---|---|---|---|
| `id` | bigint | sim | serial |  |
| `acompanhamento_id` | bigint | sim |  |  |
| `tipo` | text | sim |  | CRITICIDADE_VITAL (A = 6, 24 h) · ESCORE_ALTO (prioridade ALTA, 72 h) · GATILHO (regra da linha) · PERDA_SEGUIMENTO (tentativas sem sucesso) |
| `gatilho_id` | integer |  |  |  |
| `gatilho_chave` | integer |  | gerada: COALESCE(gatilho_id, 0) | Calculada: gatilho_id ou 0. Permite a unicidade de pendência por tipo e gatilho |
| `descricao` | text | sim |  |  |
| `exige_contato` | boolean | sim | true | true = entra na fila do operador com precedência e o prazo se cumpre com contato síncrono · false = decisão só da supervisão (NAVEGACAO_APS, ROTEAMENTO, PERDA_SEGUIMENTO) |
| `criado_em` | timestamp with time zone | sim | now() |  |
| `prazo_em` | timestamp with time zone |  |  | criado_em + prazo do tipo/gatilho |
| `evidencia_ate` | timestamp with time zone |  |  | Data do dado mais recente que sustentou o alerta. Um mesmo dado nunca gera dois alertas |
| `status` | text | sim | 'ABERTO'::text | ABERTO aguarda contato · CONTATADO contato feito, aguarda conduta · RESOLVIDO conduta registrada ou condição normalizada · CANCELADO encerrado ou deixou de valer antes do contato |
| `contatado_em` | timestamp with time zone |  |  | Quando foi feito o contato síncrono que cumpriu o prazo |
| `contato_id` | bigint |  |  | Contato que cumpriu o prazo |
| `resolvido_em` | timestamp with time zone |  |  | Quando foi resolvido ou cancelado |
| `conduta` | text |  |  | Conduta da supervisão ou motivo do encerramento automático |

Chaves e restrições:

- PK: `PRIMARY KEY (id)`
- FK: `FOREIGN KEY (acompanhamento_id) REFERENCES acompanhamento(id) ON DELETE CASCADE`
- FK: `FOREIGN KEY (contato_id) REFERENCES contato(id)`
- FK: `FOREIGN KEY (gatilho_id) REFERENCES gatilho(id)`
- Check: `CHECK (((tipo = 'GATILHO') = (gatilho_id IS NOT NULL)))`
- Check: `CHECK (((status <> 'CONTATADO') OR (contatado_em IS NOT NULL)))`
- Check: `CHECK (((status IN ('RESOLVIDO', 'CANCELADO')) = (resolvido_em IS NOT NULL)))`
- Check: `CHECK ((status IN ('ABERTO', 'CONTATADO', 'RESOLVIDO', 'CANCELADO')))`
- Check: `CHECK ((tipo IN ('CRITICIDADE_VITAL', 'ESCORE_ALTO', 'GATILHO', 'PERDA_SEGUIMENTO')))`
- Índice único: `alerta (acompanhamento_id, tipo, gatilho_chave) WHERE (status IN ('ABERTO', 'CONTATADO'))`

## Visão de consulta

### vw_matriz_regras

Matriz em forma legível: cada critério/gatilho com suas regras (uma linha por regra; regras do mesmo item se ligam por OU)

| Coluna | Tipo | Obrigatória | Padrão | Descrição |
|---|---|---|---|---|
| `linha_cuidado` | text |  |  |  |
| `versao` | text |  |  |  |
| `ativa` | boolean |  |  |  |
| `item` | text |  |  |  |
| `dimensao` | bpchar |  |  |  |
| `grupo` | text |  |  |  |
| `nivel` | text |  |  |  |
| `pontos` | integer |  |  |  |
| `efeito` | text |  |  |  |
| `prazo_horas` | integer |  |  |  |
| `descricao` | text |  |  |  |
| `regra_id` | integer |  |  |  |
| `regra` | text |  |  |  |
