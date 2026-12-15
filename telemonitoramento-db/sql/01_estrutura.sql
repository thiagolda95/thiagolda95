-- =============================================================================
-- Motor de priorização do Telemonitoramento na APS
-- 01 · Estrutura (tabelas, chaves e índices)
--
-- Baseado no "Protocolo de Telemonitoramento na APS" (13/11/2026), capítulos 6,
-- 8, 9 e 11. Banco alvo: PostgreSQL 14 ou superior.
--
-- Organização:
--   1. Catálogo / parametrização  -> as regras da matriz são DADOS, não código.
--   2. Dados operacionais          -> cidadão, acompanhamento (chamado), contatos,
--                                     medições, achados, eventos, orientações.
--   3. Saída do motor              -> histórico de classificações e alertas.
-- =============================================================================

CREATE SCHEMA IF NOT EXISTS telemon;
SET search_path = telemon, public;

-- "Agora" do motor. Em produção é now(). Para simular uma data (testes,
-- reprocessamento histórico) basta: SET telemon.agora = '2026-11-20 08:00-04';
CREATE OR REPLACE FUNCTION fn_agora() RETURNS timestamptz
LANGUAGE sql STABLE AS $$
    SELECT coalesce(nullif(current_setting('telemon.agora', true), '')::timestamptz, now())
$$;

-- -----------------------------------------------------------------------------
-- 1. CATÁLOGO / PARAMETRIZAÇÃO
-- -----------------------------------------------------------------------------

-- Parâmetros numéricos globais (prazos, cortes de alerta, cotas da fila...).
CREATE TABLE parametro (
    chave       text PRIMARY KEY,
    valor       numeric NOT NULL,
    descricao   text NOT NULL
);

-- Linhas de cuidado (HAS, DM, PNAR, TB, COVID, e as sem matriz).
CREATE TABLE linha_cuidado (
    codigo          text PRIMARY KEY,
    nome            text NOT NULL,
    possui_matriz   boolean NOT NULL DEFAULT true
);

-- Versão de matriz de uma linha de cuidado. Apenas uma ativa por linha.
CREATE TABLE matriz (
    id              serial PRIMARY KEY,
    linha_cuidado   text NOT NULL REFERENCES linha_cuidado,
    versao          text NOT NULL,
    vigente_desde   date NOT NULL,
    ativa           boolean NOT NULL DEFAULT true,
    observacao      text,
    UNIQUE (linha_cuidado, versao)
);
CREATE UNIQUE INDEX matriz_uma_ativa_por_linha ON matriz (linha_cuidado) WHERE ativa;

-- Faixas de prioridade (item 6.3) e a modalidade que cada uma implica.
CREATE TABLE faixa_prioridade (
    prioridade              text PRIMARY KEY CHECK (prioridade IN ('BAIXA','MODERADA','ALTA')),
    ordem                   int  NOT NULL UNIQUE,          -- 1 = menos grave
    escore_min              int  NOT NULL,
    escore_max              int,                           -- NULL = sem teto
    modalidade              text NOT NULL CHECK (modalidade IN ('SINCRONO','ASSINCRONO')),
    intervalo_padrao_dias   int  NOT NULL,                 -- cadência se nada for pactuado
    reavaliacao_sincrona_dias int,                         -- BAIXA: reavaliação síncrona trimestral
    descricao               text NOT NULL
);

-- Tipos de medição aceitos, com faixa de plausibilidade (barra erros de digitação).
CREATE TABLE tipo_medicao (
    codigo          text PRIMARY KEY,
    nome            text NOT NULL,
    unidade         text NOT NULL,
    minimo_plausivel numeric NOT NULL,
    maximo_plausivel numeric NOT NULL
);

-- Eventos assistenciais contados em janelas (urgência, internação).
CREATE TABLE tipo_evento (
    codigo  text PRIMARY KEY,
    nome    text NOT NULL
);

-- Fatores: tudo o que é "presente/ausente" para o motor: sintomas, sinais,
-- comorbidades, complicações, tratamentos, barreiras sociais, fatores
-- psicológicos, gestação...
CREATE TABLE fator (
    codigo          text PRIMARY KEY,
    nome            text NOT NULL,
    tipo            text NOT NULL CHECK (tipo IN (
                        'SINTOMA','SINAL','CONDICAO','COMPLICACAO','TRATAMENTO',
                        'SOCIAL','COMPORTAMENTAL','PSICOLOGICO','GESTACAO','RISCO_CV','PROCESSO')),
    validade_dias   int CHECK (validade_dias > 0),   -- NULL = vale até ser encerrado
    fonte           text                              -- de onde costuma vir (PEC, SIT seção x)
);

-- Agrupamentos de fatores usados pelas regras (ex.: LISTA_B_HAS, BARREIRA_GRAVE).
CREATE TABLE grupo_fator (
    grupo   text NOT NULL,
    fator   text NOT NULL REFERENCES fator ON DELETE CASCADE,
    PRIMARY KEY (grupo, fator)
);

-- Mapeamento CID-10 / CIAP-2 (Problemas e Condições do PEC) -> fator.
-- Comparação por prefixo, sem ponto: 'I10' casa com 'I10', 'I10.0', 'I100'.
CREATE TABLE fator_codigo_clinico (
    sistema         text NOT NULL CHECK (sistema IN ('CID10','CIAP2')),
    prefixo         text NOT NULL,
    fator           text NOT NULL REFERENCES fator ON DELETE CASCADE,
    PRIMARY KEY (sistema, prefixo, fator)
);

-- Critério = uma linha das tabelas da matriz (dimensão + nível + pontos).
-- Pontuação da dimensão = soma, entre grupos, do MAIOR ponto atendido em cada grupo.
--   * Dimensões A, B, C e D: um único grupo -> vale o nível mais grave (item 6.2).
--   * Dimensão E: um grupo por fator customizável -> os fatores se somam.
CREATE TABLE criterio (
    id          serial PRIMARY KEY,
    matriz_id   int  NOT NULL REFERENCES matriz ON DELETE CASCADE,
    dimensao    char(1) NOT NULL CHECK (dimensao IN ('A','B','C','D','E')),
    grupo       text NOT NULL,
    nivel       text NOT NULL,
    pontos      int  NOT NULL CHECK (pontos >= 0),
    descricao   text NOT NULL
);
CREATE INDEX ON criterio (matriz_id);

-- Gatilhos: regras que NÃO somam pontos, mas geram ação (item 6.3 e cap. 8):
--   ALERTA_24H       sobe para supervisão em 24 h (sinais de alerta, seção 9.2)
--   NAVEGACAO_APS    navegação à APS no prazo (ex.: alerta HIPERDIA >= 160/100 em 72 h)
--   PRIORIDADE_ALTA  força prioridade ALTA (ex.: faltoso de TDO na TB)
--   ROTEAMENTO       indica outra linha de cuidado (ex.: gestante -> PNAR)
CREATE TABLE gatilho (
    id              serial PRIMARY KEY,
    matriz_id       int  NOT NULL REFERENCES matriz ON DELETE CASCADE,
    codigo          text NOT NULL,
    descricao       text NOT NULL,
    efeito          text NOT NULL CHECK (efeito IN ('ALERTA_24H','NAVEGACAO_APS','PRIORIDADE_ALTA','ROTEAMENTO')),
    prazo_horas     int,
    linha_destino   text REFERENCES linha_cuidado,
    UNIQUE (matriz_id, codigo),
    CHECK (efeito <> 'ROTEAMENTO' OR linha_destino IS NOT NULL)
);

-- Regra = conjunto de condições ligadas por "E". Várias regras de um mesmo
-- critério/gatilho se ligam por "OU". Ex.: PAS >= 180 E sintoma de alarme.
CREATE TABLE regra (
    id          serial PRIMARY KEY,
    criterio_id int REFERENCES criterio ON DELETE CASCADE,
    gatilho_id  int REFERENCES gatilho  ON DELETE CASCADE,
    descricao   text,
    CHECK (num_nonnulls(criterio_id, gatilho_id) = 1)
);
CREATE INDEX ON regra (criterio_id);
CREATE INDEX ON regra (gatilho_id);

-- Condição atômica de uma regra.
--   SEMPRE            verdadeira (piso da dimensão, ex.: "sintomas leves ou ausentes")
--   FATOR             fator (ou qualquer fator do grupo) ativo
--   CONTAGEM_FATORES  quantidade de fatores ativos do grupo (ex.: >= 2 doenças crônicas)
--   MEDICAO           valor de medição agregado (última, média das N últimas, pior na janela)
--   VARIACAO_MEDICAO  queda/aumento entre a última leitura e a referência da janela
--   IDADE             idade em anos
--   EVENTO            nº de eventos (urgência, internação) na janela
--   ADESAO            % de orientações cumpridas na última avaliação (seção 9.1)
CREATE TABLE regra_condicao (
    id          serial PRIMARY KEY,
    regra_id    int  NOT NULL REFERENCES regra ON DELETE CASCADE,
    tipo        text NOT NULL CHECK (tipo IN ('SEMPRE','FATOR','CONTAGEM_FATORES','MEDICAO',
                                              'VARIACAO_MEDICAO','IDADE','EVENTO','ADESAO')),
    fator       text REFERENCES fator,
    grupo_fator text,
    medicao     text REFERENCES tipo_medicao,
    agregacao   text CHECK (agregacao IN ('ULTIMA','MEDIA_ULTIMAS','PIOR')),
    n_leituras  int  CHECK (n_leituras > 0),
    janela_horas int CHECK (janela_horas > 0),
    evento      text REFERENCES tipo_evento,
    direcao     text CHECK (direcao IN ('QUEDA','AUMENTO')),
    unidade     text CHECK (unidade IN ('PCT','ABS')),
    operador    text CHECK (operador IN ('>','>=','<','<=','=','ENTRE')),
    v1          numeric,
    v2          numeric,
    negar       boolean NOT NULL DEFAULT false,
    -- coerência mínima por tipo
    CHECK (tipo <> 'FATOR'            OR num_nonnulls(fator, grupo_fator) = 1),
    CHECK (tipo <> 'CONTAGEM_FATORES' OR (grupo_fator IS NOT NULL AND operador IS NOT NULL)),
    CHECK (tipo <> 'MEDICAO'          OR (medicao IS NOT NULL AND agregacao IS NOT NULL AND operador IS NOT NULL)),
    CHECK (tipo <> 'MEDICAO'          OR agregacao <> 'PIOR' OR (janela_horas IS NOT NULL AND operador IN ('>','>=','<','<='))),
    CHECK (tipo <> 'VARIACAO_MEDICAO' OR (medicao IS NOT NULL AND direcao IS NOT NULL AND unidade IS NOT NULL
                                          AND janela_horas IS NOT NULL AND operador IS NOT NULL)),
    CHECK (tipo <> 'IDADE'            OR operador IS NOT NULL),
    CHECK (tipo <> 'EVENTO'           OR (evento IS NOT NULL AND janela_horas IS NOT NULL AND operador IS NOT NULL)),
    CHECK (tipo <> 'ADESAO'           OR operador IS NOT NULL),
    CHECK (operador IS NULL OR v1 IS NOT NULL),
    CHECK (operador IS DISTINCT FROM 'ENTRE' OR v2 IS NOT NULL)
);
CREATE INDEX ON regra_condicao (regra_id);

-- -----------------------------------------------------------------------------
-- 2. DADOS OPERACIONAIS
-- -----------------------------------------------------------------------------

CREATE TABLE unidade_saude (
    cnes        text PRIMARY KEY,
    nome        text NOT NULL,
    distrito    text              -- Norte, Sul, Leste, Oeste, Rural
);

CREATE TABLE cidadao (
    id              bigserial PRIMARY KEY,
    cns             text UNIQUE,
    cpf             text UNIQUE,
    nome            text NOT NULL,
    nome_mae        text,
    data_nascimento date NOT NULL,
    sexo            text,
    telefone        text,
    email           text,
    unidade_cnes    text REFERENCES unidade_saude,
    recusa_tcle_em  timestamptz,      -- recusa impede nova extração (seção 9, item 4-5)
    obito_em        date,
    criado_em       timestamptz NOT NULL DEFAULT now()
);

-- Espelho dos Problemas e Condições do PEC (CID-10 / CIAP-2).
CREATE TABLE problema_condicao (
    id              bigserial PRIMARY KEY,
    cidadao_id      bigint NOT NULL REFERENCES cidadao ON DELETE CASCADE,
    sistema         text NOT NULL CHECK (sistema IN ('CID10','CIAP2')),
    codigo          text NOT NULL,
    situacao        text NOT NULL DEFAULT 'ATIVO' CHECK (situacao IN ('ATIVO','RESOLVIDO')),
    inicio_em       timestamptz,
    fim_em          timestamptz,
    origem          text NOT NULL DEFAULT 'PEC',
    registrado_em   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX ON problema_condicao (cidadao_id);

-- Acompanhamento = o "chamado" do SIT: um cidadão numa linha de cuidado.
CREATE TABLE acompanhamento (
    id                      bigserial PRIMARY KEY,
    cidadao_id              bigint NOT NULL REFERENCES cidadao ON DELETE CASCADE,
    linha_cuidado           text   NOT NULL REFERENCES linha_cuidado,
    status                  text   NOT NULL DEFAULT 'ATIVO' CHECK (status IN ('ATIVO','ENCERRADO')),
    origem                  text   NOT NULL DEFAULT 'EXTRACAO'
                            CHECK (origem IN ('EXTRACAO','TRIAGEM_ATIVA','INDICACAO_TELESSAUDE',
                                              'RETORNO_SISREG','ROTEAMENTO')),
    chamado_origem_id       bigint REFERENCES acompanhamento,   -- retorno pós-exame SISREG (cap. 11)
    incluido_em             timestamptz NOT NULL DEFAULT now(),
    intervalo_pactuado_dias int CHECK (intervalo_pactuado_dias > 0),      -- contatos síncronos
    questionarios_por_mes   int CHECK (questionarios_por_mes IN (1,2,4)), -- automonitoramento
    desfecho                text CHECK (desfecho IN (
                                'ALTA_APS','AGUARDANDO_EXAMES_SISREG','ENCAMINHADO_PRESENCIAL',
                                'RECUSA','FORA_DE_PERFIL','MUDANCA_MUNICIPIO','OBITO','PERDA_SEGUIMENTO')),
    encerrado_em            timestamptz,
    classificacao_atual_id  bigint,        -- FK adicionada abaixo
    CHECK ((status = 'ENCERRADO') = (desfecho IS NOT NULL))
);
CREATE UNIQUE INDEX acompanhamento_um_ativo_por_linha
    ON acompanhamento (cidadao_id, linha_cuidado) WHERE status = 'ATIVO';

-- Contato com o cidadão. acompanhamento_id NULL = o contato cobre todas as
-- linhas ativas do cidadão (seção 9, item 3: múltiplas condições).
CREATE TABLE contato (
    id                  bigserial PRIMARY KEY,
    cidadao_id          bigint NOT NULL REFERENCES cidadao ON DELETE CASCADE,
    acompanhamento_id   bigint REFERENCES acompanhamento,
    realizado_em        timestamptz NOT NULL,
    modalidade          text NOT NULL CHECK (modalidade IN ('SINCRONO','ASSINCRONO')),
    -- tipoParticipacaoCidadao do PEC (seção 3.1)
    canal               text NOT NULL CHECK (canal IN ('PRESENCIAL','CHAMADA_VIDEO','CHAMADA_VOZ',
                                                       'EMAIL','MENSAGEM','OUTROS','NAO_PARTICIPOU')),
    sucesso             boolean NOT NULL,
    profissional        text,
    observacao          text,
    registrado_em       timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX ON contato (cidadao_id, realizado_em DESC);

-- Medições (PEC, SIT, automonitoramento, MAPAS, dispositivos).
CREATE TABLE medicao (
    id              bigserial PRIMARY KEY,
    cidadao_id      bigint  NOT NULL REFERENCES cidadao ON DELETE CASCADE,
    tipo            text    NOT NULL REFERENCES tipo_medicao,
    valor           numeric NOT NULL,
    medido_em       timestamptz NOT NULL,
    origem          text NOT NULL DEFAULT 'SIT'
                    CHECK (origem IN ('PEC','SIT','AUTOMONITORAMENTO','MAPAS','DISPOSITIVO')),
    contato_id      bigint REFERENCES contato,
    invalidada      boolean NOT NULL DEFAULT false,   -- correção sem apagar histórico
    registrado_em   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX ON medicao (cidadao_id, tipo, medido_em DESC);

-- Achados: fatores registrados diretamente (sintomas, barreiras, uso de
-- insulina, autocuidado comprometido...). fim_em fecha o achado.
CREATE TABLE achado (
    id              bigserial PRIMARY KEY,
    cidadao_id      bigint NOT NULL REFERENCES cidadao ON DELETE CASCADE,
    fator           text   NOT NULL REFERENCES fator,
    inicio_em       timestamptz NOT NULL DEFAULT telemon.fn_agora(),
    fim_em          timestamptz,
    origem          text NOT NULL DEFAULT 'SIT',
    contato_id      bigint REFERENCES contato,
    observacao      text,
    registrado_em   timestamptz NOT NULL DEFAULT now(),
    CHECK (fim_em IS NULL OR fim_em >= inicio_em)
);
CREATE INDEX ON achado (cidadao_id, fator);

-- Atendimentos de urgência e internações (SIT seção 11 / PEC).
CREATE TABLE evento_assistencial (
    id              bigserial PRIMARY KEY,
    cidadao_id      bigint NOT NULL REFERENCES cidadao ON DELETE CASCADE,
    tipo            text   NOT NULL REFERENCES tipo_evento,
    ocorrido_em     timestamptz NOT NULL,
    origem          text NOT NULL DEFAULT 'SIT',
    observacao      text,
    registrado_em   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX ON evento_assistencial (cidadao_id, tipo, ocorrido_em DESC);

-- Orientações dadas num contato e avaliadas no contato seguinte (seção 9.1).
CREATE TABLE orientacao (
    id                  bigserial PRIMARY KEY,
    cidadao_id          bigint NOT NULL REFERENCES cidadao ON DELETE CASCADE,
    acompanhamento_id   bigint REFERENCES acompanhamento,   -- NULL = vale para todas as linhas
    contato_id          bigint NOT NULL REFERENCES contato, -- contato em que foi dada
    descricao           text   NOT NULL,
    status              text   NOT NULL DEFAULT 'PENDENTE'
                        CHECK (status IN ('PENDENTE','CUMPRIDA','NAO_CUMPRIDA')),
    avaliada_contato_id bigint REFERENCES contato,          -- contato em que foi avaliada
    CHECK ((status = 'PENDENTE') = (avaliada_contato_id IS NULL))
);
CREATE INDEX ON orientacao (cidadao_id, avaliada_contato_id);

-- -----------------------------------------------------------------------------
-- 3. SAÍDA DO MOTOR
-- -----------------------------------------------------------------------------

-- Histórico de classificações. Uma linha nova só é gravada quando o resultado muda.
CREATE TABLE classificacao (
    id                  bigserial PRIMARY KEY,
    acompanhamento_id   bigint NOT NULL REFERENCES acompanhamento ON DELETE CASCADE,
    matriz_id           int    NOT NULL REFERENCES matriz,
    calculada_em        timestamptz NOT NULL,
    motivo              text NOT NULL,                  -- o que disparou o recálculo
    pontos_a            int NOT NULL,
    pontos_b            int NOT NULL,
    pontos_c            int NOT NULL,
    pontos_d            int NOT NULL,
    pontos_e            int NOT NULL,
    escore              int NOT NULL,
    nivel_criticidade   text,
    prioridade          text NOT NULL REFERENCES faixa_prioridade,
    prioridade_forcada  boolean NOT NULL DEFAULT false, -- gatilho PRIORIDADE_ALTA
    alerta_vital        boolean NOT NULL,               -- criticidade = 6
    modalidade          text NOT NULL,
    adesao_pct          numeric,
    detalhe             jsonb NOT NULL                  -- critérios atendidos e evidências
);
CREATE INDEX ON classificacao (acompanhamento_id, calculada_em DESC);

ALTER TABLE acompanhamento
    ADD CONSTRAINT acompanhamento_classificacao_fk
    FOREIGN KEY (classificacao_atual_id) REFERENCES classificacao DEFERRABLE INITIALLY DEFERRED;

-- Alertas / pendências com prazo (SLA).
--   ABERTO     aguarda contato síncrono dentro do prazo (entra na fila com precedência)
--   CONTATADO  contato feito (prazo cumprido); aguarda conduta da supervisão
--   RESOLVIDO  conduta registrada ou condição normalizada após o contato
--   CANCELADO  acompanhamento encerrado ou escore deixou de ser alto antes do contato
CREATE TABLE alerta (
    id                  bigserial PRIMARY KEY,
    acompanhamento_id   bigint NOT NULL REFERENCES acompanhamento ON DELETE CASCADE,
    tipo                text NOT NULL CHECK (tipo IN ('CRITICIDADE_VITAL','ESCORE_ALTO','GATILHO','PERDA_SEGUIMENTO')),
    gatilho_id          int REFERENCES gatilho,
    gatilho_chave       int GENERATED ALWAYS AS (coalesce(gatilho_id, 0)) STORED,
    descricao           text NOT NULL,
    exige_contato       boolean NOT NULL DEFAULT true,  -- false = decisão só da supervisão
    criado_em           timestamptz NOT NULL,
    prazo_em            timestamptz,
    evidencia_ate       timestamptz,       -- dado mais recente que sustentou o alerta
    status              text NOT NULL DEFAULT 'ABERTO'
                        CHECK (status IN ('ABERTO','CONTATADO','RESOLVIDO','CANCELADO')),
    contatado_em        timestamptz,
    contato_id          bigint REFERENCES contato,
    resolvido_em        timestamptz,
    conduta             text,
    CHECK (tipo <> 'GATILHO' OR gatilho_id IS NOT NULL)
);
-- No máximo um alerta pendente por (acompanhamento, tipo, gatilho).
CREATE UNIQUE INDEX alerta_um_pendente
    ON alerta (acompanhamento_id, tipo, gatilho_chave) WHERE status IN ('ABERTO','CONTATADO');
CREATE INDEX ON alerta (status, prazo_em);
