-- =============================================================================
-- Banco do Telemonitoramento na APS: motor de priorização
-- 01 · Estrutura (tabelas, chaves, restrições, índices e dicionário de dados)
--
-- Baseado no "Protocolo de Telemonitoramento na APS" (13/11/2026), capítulos
-- 6, 8, 9 e 11. Banco alvo: PostgreSQL 14 ou superior.
--
-- Este arquivo só cria a estrutura. Não há funções nem gatilhos de banco: o
-- cálculo da classificação, a geração de alertas e a fila do operador ficam a
-- cargo da aplicação, conforme docs/especificacao_do_motor.md.
--
-- Organização:
--   1. Catálogo / parametrização  -> as regras das matrizes são DADOS.
--   2. Dados operacionais          -> cidadão, acompanhamento, contatos,
--                                     medições, achados, eventos, orientações.
--   3. Resultado da classificação  -> histórico de classificações e alertas.
--   4. Visão de consulta da matriz (somente leitura).
-- =============================================================================

CREATE SCHEMA IF NOT EXISTS telemon;
COMMENT ON SCHEMA telemon IS 'Telemonitoramento na APS: catálogo das matrizes de priorização, dados do acompanhamento e resultado da classificação';
SET search_path = telemon, public;

-- -----------------------------------------------------------------------------
-- 1. CATÁLOGO / PARAMETRIZAÇÃO
-- -----------------------------------------------------------------------------

CREATE TABLE parametro (
    chave       text PRIMARY KEY,
    valor       numeric NOT NULL,
    descricao   text NOT NULL
);
COMMENT ON TABLE  parametro IS 'Parâmetros numéricos globais: prazos, corte de alerta vital, tentativas, cotas da fila (itens 6.3, 6.6 e 11.2)';
COMMENT ON COLUMN parametro.chave IS 'Identificador do parâmetro, ex.: PRAZO_ALERTA_VITAL_HORAS';

CREATE TABLE linha_cuidado (
    codigo          text PRIMARY KEY,
    nome            text NOT NULL,
    possui_matriz   boolean NOT NULL DEFAULT true
);
COMMENT ON TABLE  linha_cuidado IS 'Linhas de cuidado do telemonitoramento (HAS, DM, PNAR, TB, COVID e as sem matriz)';
COMMENT ON COLUMN linha_cuidado.possui_matriz IS 'false = sem matriz de priorização (sífilis na gestação, hanseníase, HPV): cadência por parâmetro ou pactuação';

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
COMMENT ON TABLE  matriz IS 'Versão da matriz de priorização de uma linha de cuidado. Nova versão = nova linha; a anterior fica inativa e continua referenciada pelo histórico';
COMMENT ON COLUMN matriz.ativa IS 'Apenas uma matriz ativa por linha de cuidado (índice matriz_uma_ativa_por_linha)';

CREATE TABLE faixa_prioridade (
    prioridade                  text PRIMARY KEY CHECK (prioridade IN ('BAIXA','MODERADA','ALTA')),
    ordem                       int  NOT NULL UNIQUE,
    escore_min                  int  NOT NULL,
    escore_max                  int,
    modalidade                  text NOT NULL CHECK (modalidade IN ('SINCRONO','ASSINCRONO')),
    intervalo_padrao_dias       int  NOT NULL CHECK (intervalo_padrao_dias > 0),
    reavaliacao_sincrona_dias   int  CHECK (reavaliacao_sincrona_dias > 0),
    descricao                   text NOT NULL,
    CHECK (escore_max IS NULL OR escore_max >= escore_min)
);
COMMENT ON TABLE  faixa_prioridade IS 'Faixas de prioridade pelo escore total (item 6.3) e a modalidade de contato que cada uma implica (6.4 e 6.5)';
COMMENT ON COLUMN faixa_prioridade.ordem IS '1 = menos grave. Usada para saber se a prioridade piorou (reclassificado)';
COMMENT ON COLUMN faixa_prioridade.escore_max IS 'NULL = sem teto';
COMMENT ON COLUMN faixa_prioridade.intervalo_padrao_dias IS 'Cadência de contato quando nada foi pactuado no acompanhamento';
COMMENT ON COLUMN faixa_prioridade.reavaliacao_sincrona_dias IS 'BAIXA: reavaliação síncrona trimestral, mesmo em automonitoramento';

CREATE TABLE tipo_medicao (
    codigo              text PRIMARY KEY,
    nome                text NOT NULL,
    unidade             text NOT NULL,
    minimo_plausivel    numeric NOT NULL,
    maximo_plausivel    numeric NOT NULL,
    CHECK (maximo_plausivel > minimo_plausivel)
);
COMMENT ON TABLE  tipo_medicao IS 'Tipos de medição aceitos (PA, glicemia, SpO2, peso...)';
COMMENT ON COLUMN tipo_medicao.minimo_plausivel IS 'Abaixo disto o valor é erro de digitação e deve ser recusado na entrada';
COMMENT ON COLUMN tipo_medicao.maximo_plausivel IS 'Acima disto o valor é erro de digitação e deve ser recusado na entrada';

CREATE TABLE tipo_evento (
    codigo  text PRIMARY KEY,
    nome    text NOT NULL
);
COMMENT ON TABLE tipo_evento IS 'Eventos assistenciais contados em janelas de tempo (urgência, internação), dimensão B';

CREATE TABLE fator (
    codigo          text PRIMARY KEY,
    nome            text NOT NULL,
    tipo            text NOT NULL CHECK (tipo IN (
                        'SINTOMA','SINAL','CONDICAO','COMPLICACAO','TRATAMENTO',
                        'SOCIAL','COMPORTAMENTAL','PSICOLOGICO','GESTACAO','RISCO_CV','PROCESSO')),
    validade_dias   int CHECK (validade_dias > 0),
    fonte           text
);
COMMENT ON TABLE  fator IS 'Tudo o que é presente/ausente para a matriz: sintomas, sinais, comorbidades, complicações, tratamentos, barreiras sociais, fatores psicológicos, gestação, processo (faltoso de TDO)';
COMMENT ON COLUMN fator.validade_dias IS 'Por quantos dias um achado deste fator vale sem ser encerrado. NULL = vale até ser encerrado (fim_em)';
COMMENT ON COLUMN fator.fonte IS 'Onde o dado costuma ser coletado (PEC, seção do SIT, GAL...)';

CREATE TABLE grupo_fator (
    grupo   text NOT NULL,
    fator   text NOT NULL REFERENCES fator ON DELETE CASCADE,
    PRIMARY KEY (grupo, fator)
);
CREATE INDEX ON grupo_fator (fator);
COMMENT ON TABLE grupo_fator IS 'Agrupamentos de fatores usados pelas regras (ex.: LISTA_B_HAS, BARREIRA_GRAVE, ALARME_HAS). Um fator pode estar em vários grupos';

CREATE TABLE fator_codigo_clinico (
    sistema     text NOT NULL CHECK (sistema IN ('CID10','CIAP2')),
    prefixo     text NOT NULL CHECK (prefixo ~ '^[A-Z0-9]+$'),
    fator       text NOT NULL REFERENCES fator ON DELETE CASCADE,
    PRIMARY KEY (sistema, prefixo, fator)
);
CREATE INDEX ON fator_codigo_clinico (fator);
COMMENT ON TABLE  fator_codigo_clinico IS 'Tradução dos Problemas e Condições do PEC (CID-10 / CIAP-2) em fatores';
COMMENT ON COLUMN fator_codigo_clinico.prefixo IS 'Código sem ponto, em maiúsculas. Casa por prefixo: I10 casa com I10, I10.0 e I100';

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
COMMENT ON TABLE  criterio IS 'Uma linha das tabelas da matriz: dimensão, nível e pontos. Atendido quando ao menos uma de suas regras é verdadeira';
COMMENT ON COLUMN criterio.dimensao IS 'A criticidade clínica · B vulnerabilidade clínica · C barreiras e fragilidade · D adesão · E fatores customizáveis';
COMMENT ON COLUMN criterio.grupo IS 'Pontos da dimensão = soma, entre grupos, do maior ponto atendido em cada grupo. A a D usam um grupo só (vale o nível mais grave); em E cada fator tem o seu grupo (os fatores se somam)';
COMMENT ON COLUMN criterio.nivel IS 'Nome do nível (Leve, Moderado, Grave, Crítico...). Em A, é o nível de criticidade exibido';

CREATE TABLE gatilho (
    id              serial PRIMARY KEY,
    matriz_id       int  NOT NULL REFERENCES matriz ON DELETE CASCADE,
    codigo          text NOT NULL,
    descricao       text NOT NULL,
    efeito          text NOT NULL CHECK (efeito IN ('ALERTA_24H','NAVEGACAO_APS','PRIORIDADE_ALTA','ROTEAMENTO')),
    prazo_horas     int  CHECK (prazo_horas > 0),
    linha_destino   text REFERENCES linha_cuidado,
    UNIQUE (matriz_id, codigo),
    CHECK (efeito <> 'ROTEAMENTO' OR linha_destino IS NOT NULL)
);
CREATE INDEX ON gatilho (matriz_id);
COMMENT ON TABLE  gatilho IS 'Regras da linha de cuidado que NÃO somam pontos, mas geram uma ação (item 6.3 e capítulo 8)';
COMMENT ON COLUMN gatilho.efeito IS 'ALERTA_24H: contato e supervisão no prazo · NAVEGACAO_APS: navegação à APS no prazo (supervisão) · PRIORIDADE_ALTA: força prioridade ALTA · ROTEAMENTO: indica outra linha de cuidado';
COMMENT ON COLUMN gatilho.prazo_horas IS 'Prazo da ação. NULL = usa o parâmetro PRAZO_ALERTA_VITAL_HORAS (ou PRAZO_ESCORE_ALTO_HORAS para PRIORIDADE_ALTA)';
COMMENT ON COLUMN gatilho.linha_destino IS 'Obrigatória para ROTEAMENTO (ex.: gestante com HAS/DM -> PNAR)';

CREATE TABLE regra (
    id          serial PRIMARY KEY,
    criterio_id int REFERENCES criterio ON DELETE CASCADE,
    gatilho_id  int REFERENCES gatilho  ON DELETE CASCADE,
    descricao   text,
    CHECK (num_nonnulls(criterio_id, gatilho_id) = 1)
);
CREATE INDEX ON regra (criterio_id);
CREATE INDEX ON regra (gatilho_id);
COMMENT ON TABLE  regra IS 'Conjunto de condições ligadas por E. As várias regras de um mesmo critério ou gatilho se ligam por OU';
COMMENT ON COLUMN regra.criterio_id IS 'Preencher exatamente um entre criterio_id e gatilho_id';
COMMENT ON COLUMN regra.descricao IS 'Leitura humana das condições (não é interpretada)';

CREATE TABLE regra_condicao (
    id              serial PRIMARY KEY,
    regra_id        int  NOT NULL REFERENCES regra ON DELETE CASCADE,
    tipo            text NOT NULL CHECK (tipo IN ('SEMPRE','FATOR','CONTAGEM_FATORES','MEDICAO',
                                                  'VARIACAO_MEDICAO','IDADE','EVENTO','ADESAO')),
    fator           text REFERENCES fator,
    grupo_fator     text,
    medicao         text REFERENCES tipo_medicao,
    agregacao       text CHECK (agregacao IN ('ULTIMA','MEDIA_ULTIMAS','PIOR')),
    n_leituras      int  CHECK (n_leituras > 0),
    janela_horas    int  CHECK (janela_horas > 0),
    evento          text REFERENCES tipo_evento,
    direcao         text CHECK (direcao IN ('QUEDA','AUMENTO')),
    unidade         text CHECK (unidade IN ('PCT','ABS')),
    operador        text CHECK (operador IN ('>','>=','<','<=','=','ENTRE')),
    v1              numeric,
    v2              numeric,
    negar           boolean NOT NULL DEFAULT false,
    -- coerência dos campos por tipo
    CHECK (tipo <> 'FATOR'            OR num_nonnulls(fator, grupo_fator) = 1),
    CHECK (tipo <> 'CONTAGEM_FATORES' OR (grupo_fator IS NOT NULL AND operador IS NOT NULL)),
    CHECK (tipo <> 'MEDICAO'          OR (medicao IS NOT NULL AND agregacao IS NOT NULL AND operador IS NOT NULL)),
    CHECK (tipo <> 'MEDICAO'          OR agregacao <> 'PIOR' OR (janela_horas IS NOT NULL AND operador IN ('>','>=','<','<='))),
    CHECK (tipo <> 'MEDICAO'          OR agregacao <> 'MEDIA_ULTIMAS' OR n_leituras IS NOT NULL),
    CHECK (tipo <> 'VARIACAO_MEDICAO' OR (medicao IS NOT NULL AND direcao IS NOT NULL AND unidade IS NOT NULL
                                          AND janela_horas IS NOT NULL AND operador IS NOT NULL)),
    CHECK (tipo <> 'IDADE'            OR operador IS NOT NULL),
    CHECK (tipo <> 'EVENTO'           OR (evento IS NOT NULL AND janela_horas IS NOT NULL AND operador IS NOT NULL)),
    CHECK (tipo <> 'ADESAO'           OR operador IS NOT NULL),
    CHECK (operador IS NULL OR v1 IS NOT NULL),
    CHECK (operador IS DISTINCT FROM 'ENTRE' OR v2 IS NOT NULL)
);
CREATE INDEX ON regra_condicao (regra_id);
COMMENT ON TABLE  regra_condicao IS 'Condição atômica de uma regra. A semântica de cada tipo está em docs/especificacao_do_motor.md';
COMMENT ON COLUMN regra_condicao.tipo IS 'SEMPRE · FATOR · CONTAGEM_FATORES · MEDICAO · VARIACAO_MEDICAO · IDADE · EVENTO · ADESAO';
COMMENT ON COLUMN regra_condicao.fator IS 'FATOR: o fator exigido (ou use grupo_fator)';
COMMENT ON COLUMN regra_condicao.grupo_fator IS 'FATOR: qualquer fator do grupo ativo · CONTAGEM_FATORES: grupo cujos fatores ativos são contados';
COMMENT ON COLUMN regra_condicao.agregacao IS 'MEDICAO: ULTIMA (leitura mais recente) · MEDIA_ULTIMAS (média das n_leituras mais recentes) · PIOR (maior valor para > e >=, menor para < e <=, na janela)';
COMMENT ON COLUMN regra_condicao.janela_horas IS 'Só considera dados com data dentro das últimas janela_horas antes do cálculo';
COMMENT ON COLUMN regra_condicao.direcao IS 'VARIACAO_MEDICAO: QUEDA (referência = maior valor anterior na janela) ou AUMENTO (referência = menor valor anterior)';
COMMENT ON COLUMN regra_condicao.unidade IS 'VARIACAO_MEDICAO: PCT (% da referência) ou ABS (mesma unidade da medição)';
COMMENT ON COLUMN regra_condicao.operador IS 'Comparação do valor apurado com v1 (ENTRE: v1 a v2, inclusive)';
COMMENT ON COLUMN regra_condicao.negar IS 'Inverte o resultado da condição';

-- -----------------------------------------------------------------------------
-- 2. DADOS OPERACIONAIS
-- -----------------------------------------------------------------------------

CREATE TABLE unidade_saude (
    cnes        text PRIMARY KEY,
    nome        text NOT NULL,
    distrito    text
);
COMMENT ON TABLE  unidade_saude IS 'Unidades de saúde de referência do cidadão';
COMMENT ON COLUMN unidade_saude.distrito IS 'Norte, Sul, Leste, Oeste, Rural';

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
    recusa_tcle_em  timestamptz,
    obito_em        date,
    criado_em       timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX ON cidadao (unidade_cnes);
COMMENT ON TABLE  cidadao IS 'Cidadão telemonitorado. CNS e CPF são únicos, mas opcionais (ex.: pessoa em situação de rua sem documento)';
COMMENT ON COLUMN cidadao.data_nascimento IS 'Base das condições de IDADE (dimensão E)';
COMMENT ON COLUMN cidadao.recusa_tcle_em IS 'Recusa do TCLE: impede nova inclusão em acompanhamento (protocolo 5.5)';
COMMENT ON COLUMN cidadao.obito_em IS 'Óbito: impede nova inclusão em acompanhamento';

CREATE TABLE problema_condicao (
    id              bigserial PRIMARY KEY,
    cidadao_id      bigint NOT NULL REFERENCES cidadao ON DELETE CASCADE,
    sistema         text NOT NULL CHECK (sistema IN ('CID10','CIAP2')),
    codigo          text NOT NULL,
    situacao        text NOT NULL DEFAULT 'ATIVO' CHECK (situacao IN ('ATIVO','RESOLVIDO')),
    inicio_em       timestamptz,
    fim_em          timestamptz,
    origem          text NOT NULL DEFAULT 'PEC',
    registrado_em   timestamptz NOT NULL DEFAULT now(),
    CHECK (fim_em IS NULL OR inicio_em IS NULL OR fim_em >= inicio_em)
);
CREATE INDEX ON problema_condicao (cidadao_id);
COMMENT ON TABLE  problema_condicao IS 'Espelho da lista de Problemas e Condições do PEC (CID-10 / CIAP-2). Vira fator via fator_codigo_clinico';
COMMENT ON COLUMN problema_condicao.codigo IS 'Código como veio do PEC (com ou sem ponto)';
COMMENT ON COLUMN problema_condicao.inicio_em IS 'NULL = considerar registrado_em';

CREATE TABLE acompanhamento (
    id                      bigserial PRIMARY KEY,
    cidadao_id              bigint NOT NULL REFERENCES cidadao ON DELETE CASCADE,
    linha_cuidado           text   NOT NULL REFERENCES linha_cuidado,
    status                  text   NOT NULL DEFAULT 'ATIVO' CHECK (status IN ('ATIVO','ENCERRADO')),
    origem                  text   NOT NULL DEFAULT 'EXTRACAO'
                            CHECK (origem IN ('EXTRACAO','TRIAGEM_ATIVA','INDICACAO_TELESSAUDE',
                                              'RETORNO_SISREG','ROTEAMENTO')),
    chamado_origem_id       bigint REFERENCES acompanhamento,
    incluido_em             timestamptz NOT NULL DEFAULT now(),
    intervalo_pactuado_dias int CHECK (intervalo_pactuado_dias > 0),
    questionarios_por_mes   int CHECK (questionarios_por_mes IN (1,2,4)),
    desfecho                text CHECK (desfecho IN (
                                'ALTA_APS','AGUARDANDO_EXAMES_SISREG','ENCAMINHADO_PRESENCIAL',
                                'RECUSA','FORA_DE_PERFIL','MUDANCA_MUNICIPIO','OBITO','PERDA_SEGUIMENTO')),
    encerrado_em            timestamptz,
    classificacao_atual_id  bigint,
    CHECK ((status = 'ENCERRADO') = (desfecho IS NOT NULL)),
    CHECK ((status = 'ENCERRADO') = (encerrado_em IS NOT NULL)),
    CHECK (encerrado_em IS NULL OR encerrado_em >= incluido_em)
);
CREATE UNIQUE INDEX acompanhamento_um_ativo_por_linha
    ON acompanhamento (cidadao_id, linha_cuidado) WHERE status = 'ATIVO';
CREATE INDEX ON acompanhamento (cidadao_id);
COMMENT ON TABLE  acompanhamento IS 'O "chamado" do SIT: um cidadão numa linha de cuidado, da inclusão ao desfecho (capítulo 11). Um só ATIVO por cidadão e linha';
COMMENT ON COLUMN acompanhamento.origem IS 'Como entrou: extração do PEC, triagem ativa, indicação do Telessaúde, retorno pós-SISREG ou roteamento de outra linha';
COMMENT ON COLUMN acompanhamento.chamado_origem_id IS 'Acompanhamento anterior que originou este (retorno pós-exame SISREG, roteamento)';
COMMENT ON COLUMN acompanhamento.intervalo_pactuado_dias IS 'Cadência de contato síncrono pactuada (semanal 7, quinzenal 15, mensal 30). NULL = intervalo padrão da faixa';
COMMENT ON COLUMN acompanhamento.questionarios_por_mes IS 'Automonitoramento (prioridade BAIXA): 4, 2 ou 1 questionário por mês. NULL = parâmetro QUESTIONARIOS_POR_MES_PADRAO';
COMMENT ON COLUMN acompanhamento.desfecho IS 'Obrigatório ao encerrar (capítulo 11)';
COMMENT ON COLUMN acompanhamento.classificacao_atual_id IS 'Classificação vigente (última gravada no histórico)';

CREATE TABLE contato (
    id                  bigserial PRIMARY KEY,
    cidadao_id          bigint NOT NULL REFERENCES cidadao ON DELETE CASCADE,
    acompanhamento_id   bigint REFERENCES acompanhamento,
    realizado_em        timestamptz NOT NULL,
    modalidade          text NOT NULL CHECK (modalidade IN ('SINCRONO','ASSINCRONO')),
    canal               text NOT NULL CHECK (canal IN ('PRESENCIAL','CHAMADA_VIDEO','CHAMADA_VOZ',
                                                       'EMAIL','MENSAGEM','OUTROS','NAO_PARTICIPOU')),
    sucesso             boolean NOT NULL,
    profissional        text,
    observacao          text,
    registrado_em       timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX ON contato (cidadao_id, realizado_em DESC);
CREATE INDEX ON contato (acompanhamento_id);
COMMENT ON TABLE  contato IS 'Contato (ou tentativa) com o cidadão, síncrono ou assíncrono';
COMMENT ON COLUMN contato.acompanhamento_id IS 'NULL = o contato cobre todas as linhas ativas do cidadão (múltiplas condições, seção 9 item 3)';
COMMENT ON COLUMN contato.modalidade IS 'SINCRONO: ligação/vídeo/presencial com o profissional · ASSINCRONO: questionário de automonitoramento, mensagem';
COMMENT ON COLUMN contato.canal IS 'tipoParticipacaoCidadao do PEC (seção 3.1)';
COMMENT ON COLUMN contato.sucesso IS 'false = tentativa sem sucesso (conta para perda de seguimento, 11.2)';

CREATE TABLE medicao (
    id              bigserial PRIMARY KEY,
    cidadao_id      bigint  NOT NULL REFERENCES cidadao ON DELETE CASCADE,
    tipo            text    NOT NULL REFERENCES tipo_medicao,
    valor           numeric NOT NULL,
    medido_em       timestamptz NOT NULL,
    origem          text NOT NULL DEFAULT 'SIT'
                    CHECK (origem IN ('PEC','SIT','AUTOMONITORAMENTO','MAPAS','DISPOSITIVO')),
    contato_id      bigint REFERENCES contato,
    invalidada      boolean NOT NULL DEFAULT false,
    registrado_em   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX ON medicao (cidadao_id, tipo, medido_em DESC);
COMMENT ON TABLE  medicao IS 'Medições do cidadão (PEC, SIT, automonitoramento, MAPA, dispositivos)';
COMMENT ON COLUMN medicao.medido_em IS 'Momento da medição (não do registro). É a data usada nas janelas das regras';
COMMENT ON COLUMN medicao.contato_id IS 'Contato em que a medição foi coletada, se houver';
COMMENT ON COLUMN medicao.invalidada IS 'Correção sem apagar histórico: medição invalidada não entra no cálculo';

CREATE TABLE achado (
    id              bigserial PRIMARY KEY,
    cidadao_id      bigint NOT NULL REFERENCES cidadao ON DELETE CASCADE,
    fator           text   NOT NULL REFERENCES fator,
    inicio_em       timestamptz NOT NULL DEFAULT now(),
    fim_em          timestamptz,
    origem          text NOT NULL DEFAULT 'SIT',
    contato_id      bigint REFERENCES contato,
    observacao      text,
    registrado_em   timestamptz NOT NULL DEFAULT now(),
    CHECK (fim_em IS NULL OR fim_em >= inicio_em)
);
CREATE INDEX ON achado (cidadao_id, fator);
COMMENT ON TABLE  achado IS 'Fator registrado diretamente para o cidadão: sintoma, sinal, barreira, uso de insulina, autocuidado comprometido...';
COMMENT ON COLUMN achado.fim_em IS 'Encerra o achado. Sem fim_em, vale por fator.validade_dias (ou indefinidamente)';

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
COMMENT ON TABLE evento_assistencial IS 'Atendimentos de urgência e internações (SIT seção 11 / PEC), contados na dimensão B';

CREATE TABLE orientacao (
    id                  bigserial PRIMARY KEY,
    cidadao_id          bigint NOT NULL REFERENCES cidadao ON DELETE CASCADE,
    acompanhamento_id   bigint REFERENCES acompanhamento,
    contato_id          bigint NOT NULL REFERENCES contato,
    descricao           text   NOT NULL,
    status              text   NOT NULL DEFAULT 'PENDENTE'
                        CHECK (status IN ('PENDENTE','CUMPRIDA','NAO_CUMPRIDA')),
    avaliada_contato_id bigint REFERENCES contato,
    CHECK ((status = 'PENDENTE') = (avaliada_contato_id IS NULL)),
    CHECK (avaliada_contato_id IS DISTINCT FROM contato_id)
);
CREATE INDEX ON orientacao (cidadao_id, avaliada_contato_id);
CREATE INDEX ON orientacao (avaliada_contato_id);
COMMENT ON TABLE  orientacao IS 'Orientação dada num contato e avaliada num contato seguinte. Base da adesão (seção 9.1, dimensão D)';
COMMENT ON COLUMN orientacao.acompanhamento_id IS 'NULL = vale para todas as linhas do cidadão';
COMMENT ON COLUMN orientacao.contato_id IS 'Contato em que a orientação foi dada';
COMMENT ON COLUMN orientacao.avaliada_contato_id IS 'Contato em que foi avaliada (cumprida ou não)';

-- -----------------------------------------------------------------------------
-- 3. RESULTADO DA CLASSIFICAÇÃO
-- -----------------------------------------------------------------------------

CREATE TABLE classificacao (
    id                  bigserial PRIMARY KEY,
    acompanhamento_id   bigint NOT NULL REFERENCES acompanhamento ON DELETE CASCADE,
    matriz_id           int    NOT NULL REFERENCES matriz,
    calculada_em        timestamptz NOT NULL DEFAULT now(),
    motivo              text NOT NULL,
    pontos_a            int NOT NULL CHECK (pontos_a >= 0),
    pontos_b            int NOT NULL CHECK (pontos_b >= 0),
    pontos_c            int NOT NULL CHECK (pontos_c >= 0),
    pontos_d            int NOT NULL CHECK (pontos_d >= 0),
    pontos_e            int NOT NULL CHECK (pontos_e >= 0),
    escore              int NOT NULL,
    nivel_criticidade   text,
    prioridade          text NOT NULL REFERENCES faixa_prioridade,
    prioridade_forcada  boolean NOT NULL DEFAULT false,
    alerta_vital        boolean NOT NULL DEFAULT false,
    modalidade          text NOT NULL CHECK (modalidade IN ('SINCRONO','ASSINCRONO')),
    adesao_pct          numeric CHECK (adesao_pct BETWEEN 0 AND 100),
    detalhe             jsonb NOT NULL DEFAULT '{}',
    CHECK (escore = pontos_a + pontos_b + pontos_c + pontos_d + pontos_e)
);
CREATE INDEX ON classificacao (acompanhamento_id, calculada_em DESC);
COMMENT ON TABLE  classificacao IS 'Histórico de classificações de um acompanhamento. Grava-se uma linha nova só quando o resultado muda';
COMMENT ON COLUMN classificacao.matriz_id IS 'Versão da matriz usada no cálculo';
COMMENT ON COLUMN classificacao.motivo IS 'O que disparou o recálculo (nova medição, contato, rotina diária...)';
COMMENT ON COLUMN classificacao.nivel_criticidade IS 'Nível do critério de A que contou (Leve, Moderado, Grave, Crítico)';
COMMENT ON COLUMN classificacao.prioridade_forcada IS 'true = prioridade ALTA imposta por gatilho PRIORIDADE_ALTA, independentemente do escore';
COMMENT ON COLUMN classificacao.alerta_vital IS 'true = pontos_a >= PONTOS_ALERTA_VITAL (criticidade 6): contato em 24 h, qualquer que seja o escore';
COMMENT ON COLUMN classificacao.modalidade IS 'Modalidade da faixa (o 1º contato é sempre síncrono, mesmo em BAIXA)';
COMMENT ON COLUMN classificacao.adesao_pct IS '% de orientações cumpridas na última avaliação. NULL = ainda não avaliada (1º contato)';
COMMENT ON COLUMN classificacao.detalhe IS 'Explicação: critérios e gatilhos atendidos, com evidências e a assinatura do resultado (formato na especificação)';

ALTER TABLE acompanhamento
    ADD CONSTRAINT acompanhamento_classificacao_fk
    FOREIGN KEY (classificacao_atual_id) REFERENCES classificacao DEFERRABLE INITIALLY DEFERRED;

CREATE TABLE alerta (
    id                  bigserial PRIMARY KEY,
    acompanhamento_id   bigint NOT NULL REFERENCES acompanhamento ON DELETE CASCADE,
    tipo                text NOT NULL CHECK (tipo IN ('CRITICIDADE_VITAL','ESCORE_ALTO','GATILHO','PERDA_SEGUIMENTO')),
    gatilho_id          int REFERENCES gatilho,
    gatilho_chave       int GENERATED ALWAYS AS (coalesce(gatilho_id, 0)) STORED,
    descricao           text NOT NULL,
    exige_contato       boolean NOT NULL DEFAULT true,
    criado_em           timestamptz NOT NULL DEFAULT now(),
    prazo_em            timestamptz,
    evidencia_ate       timestamptz,
    status              text NOT NULL DEFAULT 'ABERTO'
                        CHECK (status IN ('ABERTO','CONTATADO','RESOLVIDO','CANCELADO')),
    contatado_em        timestamptz,
    contato_id          bigint REFERENCES contato,
    resolvido_em        timestamptz,
    conduta             text,
    CHECK ((tipo = 'GATILHO') = (gatilho_id IS NOT NULL)),
    CHECK (status <> 'CONTATADO' OR contatado_em IS NOT NULL),
    CHECK ((status IN ('RESOLVIDO','CANCELADO')) = (resolvido_em IS NOT NULL))
);
CREATE UNIQUE INDEX alerta_um_pendente
    ON alerta (acompanhamento_id, tipo, gatilho_chave) WHERE status IN ('ABERTO','CONTATADO');
CREATE INDEX ON alerta (status, prazo_em);
CREATE INDEX ON alerta (acompanhamento_id);
COMMENT ON TABLE  alerta IS 'Pendências com prazo (SLA) geradas pela classificação ou pelos contatos';
COMMENT ON COLUMN alerta.tipo IS 'CRITICIDADE_VITAL (A = 6, 24 h) · ESCORE_ALTO (prioridade ALTA, 72 h) · GATILHO (regra da linha) · PERDA_SEGUIMENTO (tentativas sem sucesso)';
COMMENT ON COLUMN alerta.gatilho_chave IS 'Calculada: gatilho_id ou 0. Permite a unicidade de pendência por tipo e gatilho';
COMMENT ON COLUMN alerta.exige_contato IS 'true = entra na fila do operador com precedência e o prazo se cumpre com contato síncrono · false = decisão só da supervisão (NAVEGACAO_APS, ROTEAMENTO, PERDA_SEGUIMENTO)';
COMMENT ON COLUMN alerta.prazo_em IS 'criado_em + prazo do tipo/gatilho';
COMMENT ON COLUMN alerta.evidencia_ate IS 'Data do dado mais recente que sustentou o alerta. Um mesmo dado nunca gera dois alertas';
COMMENT ON COLUMN alerta.contatado_em IS 'Quando foi feito o contato síncrono que cumpriu o prazo';
COMMENT ON COLUMN alerta.contato_id IS 'Contato que cumpriu o prazo';
COMMENT ON COLUMN alerta.resolvido_em IS 'Quando foi resolvido ou cancelado';
COMMENT ON COLUMN alerta.conduta IS 'Conduta da supervisão ou motivo do encerramento automático';
COMMENT ON COLUMN alerta.status IS 'ABERTO aguarda contato · CONTATADO contato feito, aguarda conduta · RESOLVIDO conduta registrada ou condição normalizada · CANCELADO encerrado ou deixou de valer antes do contato';

-- -----------------------------------------------------------------------------
-- 4. VISÃO DE CONSULTA DA MATRIZ (somente leitura, para revisão clínica)
-- -----------------------------------------------------------------------------

CREATE VIEW vw_matriz_regras AS
SELECT m.linha_cuidado, m.versao, m.ativa,
       'CRITERIO'::text AS item, c.dimensao, c.grupo, c.nivel, c.pontos,
       NULL::text AS efeito, NULL::int AS prazo_horas,
       c.descricao, r.id AS regra_id, r.descricao AS regra
  FROM matriz m
  JOIN criterio c ON c.matriz_id = m.id
  JOIN regra r    ON r.criterio_id = c.id
UNION ALL
SELECT m.linha_cuidado, m.versao, m.ativa,
       'GATILHO', NULL, g.codigo, NULL, NULL,
       g.efeito, g.prazo_horas,
       g.descricao, r.id, r.descricao
  FROM matriz m
  JOIN gatilho g ON g.matriz_id = m.id
  JOIN regra r   ON r.gatilho_id = g.id;
COMMENT ON VIEW vw_matriz_regras IS 'Matriz em forma legível: cada critério/gatilho com suas regras (uma linha por regra; regras do mesmo item se ligam por OU)';
