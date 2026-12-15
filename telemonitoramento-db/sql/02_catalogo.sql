-- =============================================================================
-- Banco do Telemonitoramento na APS: motor de priorização
-- 02 · Catálogo: parâmetros, faixas, linhas de cuidado, fatores e as cinco
--      matrizes (HAS, DM, PNAR, TB, COVID-19) do protocolo de 13/11/2026.
--
-- Somente dados (INSERT). Rode depois de 01_estrutura.sql, num banco vazio.
-- Ids fixos e em ordem de leitura; as sequências são ajustadas no final.
--
-- ATENÇÃO: as listas completas de definidores estão nas planilhas do Anexo A
-- (MATRIZ ... v2 corrigida). Aqui estão os definidores citados no texto do
-- protocolo. Itens marcados com "CONFIRMAR" precisam de validação clínica
-- (lista no README).
-- =============================================================================

SET search_path = telemon, public;
BEGIN;

-- -----------------------------------------------------------------------------
-- Parâmetros (6.3, 6.6, 11.2)
-- -----------------------------------------------------------------------------
INSERT INTO parametro (chave, valor, descricao) VALUES
    ('INTERVALO_SEM_MATRIZ_DIAS',    7,  'Cadência de linhas sem matriz (sífilis, hanseníase, HPV) se nada for pactuado'),
    ('PONTOS_ALERTA_VITAL',          6,  'Pontos de criticidade que configuram alerta/gravidade (item 6.3)'),
    ('PRAZO_ALERTA_VITAL_HORAS',     24, 'Prazo de contato para alerta vital (item 6.3)'),
    ('PRAZO_ESCORE_ALTO_HORAS',      72, 'Prazo de contato para escore > 10 sem alerta vital (item 6.3)'),
    ('PRAZO_PERDA_SEGUIMENTO_HORAS', 72, 'Prazo para a supervisão decidir busca ativa / encerramento (CONFIRMAR)'),
    ('QUESTIONARIOS_POR_MES_PADRAO', 2,  'Automonitoramento: questionários por mês se nada for pactuado (4, 2 ou 1)'),
    ('RETENTATIVA_HORAS',            24, 'Intervalo para nova tentativa após contato sem sucesso (CONFIRMAR)'),
    ('TENTATIVAS_PERDA_SEGUIMENTO',  3,  'Tentativas sem sucesso que caracterizam perda de seguimento (11.2)'),
    ('FILA_PCT_ACOMPANHAMENTO',      30, 'Fila do operador: % acompanhamentos / contato subsequente (6.6)'),
    ('FILA_PCT_NOVOS',               30, 'Fila do operador: % novos encaminhamentos (6.6)'),
    ('FILA_PCT_REAVALIACAO',         25, 'Fila do operador: % reavaliações de automonitoramento (6.6)'),
    ('FILA_PCT_RECLASSIFICADOS',     5,  'Fila do operador: % mínimo de reclassificados (6.6; recebe o arredondamento)'),
    ('FILA_PCT_TENTATIVAS',          10, 'Fila do operador: % tentativas após contato sem sucesso (6.6)');

-- Faixas de prioridade (6.3) e cadência padrão (6.5)
INSERT INTO faixa_prioridade (prioridade, ordem, escore_min, escore_max, modalidade, intervalo_padrao_dias, reavaliacao_sincrona_dias, descricao) VALUES
    ('BAIXA',    1, 0,  5,    'ASSINCRONO', 15, 90,   'Automonitoramento após 1º contato síncrono; reavaliação síncrona trimestral'),
    ('MODERADA', 2, 6,  10,   'SINCRONO',   15, NULL, 'Telemonitoramento síncrono semanal, quinzenal ou mensal'),
    ('ALTA',     3, 11, NULL, 'SINCRONO',   7,  NULL, 'Contato síncrono prioritário em até 72 h; depois semanal ou quinzenal');

-- Linhas de cuidado
INSERT INTO linha_cuidado (codigo, nome, possui_matriz) VALUES
    ('HAS',          'Hipertensão arterial sistêmica',   true),
    ('DM',           'Diabetes mellitus',                true),
    ('PNAR',         'Gestação de alto risco',           true),
    ('TB',           'Tuberculose',                      true),
    ('COVID',        'COVID-19',                         true),
    ('HANSENIASE',   'Hanseníase (sem matriz, QSH)',     false),
    ('HPV',          'Resgate vacinal HPV (sem matriz)', false),
    ('SIFILIS_GEST', 'Sífilis na gestação (sem matriz)', false);

-- Matrizes vigentes (uma por linha com matriz)
INSERT INTO matriz (id, linha_cuidado, versao, vigente_desde, ativa, observacao) VALUES
    (1, 'HAS',   'v2', '2026-11-13', true, 'MATRIZ HAS – v2 corrigida (13/11/2026)'),
    (2, 'DM',    'v2', '2026-11-13', true, 'MATRIZ DM – v2 corrigida (13/11/2026)'),
    (3, 'PNAR',  'v2', '2026-11-13', true, 'MATRIZ PNAR – v2 corrigida (13/11/2026)'),
    (4, 'TB',    'v2', '2026-11-13', true, 'MATRIZ TB – v2 corrigida (13/11/2026)'),
    (5, 'COVID', 'v2', '2026-11-13', true, 'MATRIZ COVID – v2 corrigida (13/11/2026)');

-- Tipos de medição, com faixa de plausibilidade
INSERT INTO tipo_medicao (codigo, nome, unidade, minimo_plausivel, maximo_plausivel) VALUES
    ('DIURESE_24H',  'Diurese em 24 h',             'mL',     0,   6000),
    ('FC',           'Frequência cardíaca',         'bpm',    20,  250),
    ('FR',           'Frequência respiratória',     'irpm',   4,   80),
    ('GLIC_CAPILAR', 'Glicemia capilar',            'mg/dL',  10,  800),
    ('GLIC_JEJUM',   'Glicemia de jejum',           'mg/dL',  10,  800),
    ('HBA1C',        'Hemoglobina glicada',         '%',      3,   20),
    ('PAD',          'Pressão arterial diastólica', 'mmHg',   20,  200),
    ('PAS',          'Pressão arterial sistólica',  'mmHg',   40,  300),
    ('PESO',         'Peso',                        'kg',     0.5, 400),
    ('PROTEINURIA',  'Proteinúria (fita)',          'cruzes', 0,   4),
    ('SPO2',         'Saturação de O2',             '%',      50,  100),
    ('TEMP',         'Temperatura axilar',          '°C',     30,  45);

-- Tipos de evento assistencial (dimensão B)
INSERT INTO tipo_evento (codigo, nome) VALUES
    ('INTERNACAO', 'Internação hospitalar'),
    ('URGENCIA',   'Atendimento em urgência/emergência (RUE)');

-- -----------------------------------------------------------------------------
-- Fatores (validade_dias NULL = vale até ser encerrado; sintomas: 15 dias, CONFIRMAR)
-- -----------------------------------------------------------------------------
-- COMPLICACAO
INSERT INTO fator (codigo, nome, tipo, validade_dias, fonte) VALUES
    ('AMPUTACAO',            'Amputação de membro inferior',           'COMPLICACAO', NULL, 'PEC'),
    ('HVE',                  'Hipertrofia ventricular esquerda (LOA)', 'COMPLICACAO', NULL, 'PEC'),
    ('NEFROPATIA_DIABETICA', 'Nefropatia diabética',                   'COMPLICACAO', NULL, 'PEC'),
    ('NEUROPATIA_DIABETICA', 'Neuropatia diabética',                   'COMPLICACAO', NULL, 'PEC'),
    ('PE_DIABETICO',         'Pé diabético',                           'COMPLICACAO', NULL, 'PEC / SIT 10.5'),
    ('RETINOPATIA',          'Retinopatia',                            'COMPLICACAO', NULL, 'PEC');

-- COMPORTAMENTAL
INSERT INTO fator (codigo, nome, tipo, validade_dias, fonte) VALUES
    ('AUTOCUIDADO_COMPROMETIDO', 'Autocuidado comprometido (seção 13)', 'COMPORTAMENTAL', 90, 'SIT seção 13');

-- CONDICAO
INSERT INTO fator (codigo, nome, tipo, validade_dias, fonte) VALUES
    ('AIT',                         'Ataque isquêmico transitório',        'CONDICAO', NULL, 'PEC'),
    ('ALCOOLISMO',                  'Alcoolismo',                          'CONDICAO', NULL, 'PEC'),
    ('DAP',                         'Doença arterial periférica',          'CONDICAO', NULL, 'PEC'),
    ('DCV',                         'Doença cardiovascular / cardiopatia', 'CONDICAO', NULL, 'PEC'),
    ('DISLIPIDEMIA',                'Dislipidemia',                        'CONDICAO', NULL, 'PEC'),
    ('DM',                          'Diabetes mellitus',                   'CONDICAO', NULL, 'PEC'),
    ('DOENCA_CEREBROVASCULAR',      'Doença cerebrovascular',              'CONDICAO', NULL, 'PEC'),
    ('DOENCA_CROMOSSOMICA',         'Doença cromossômica',                 'CONDICAO', NULL, 'PEC'),
    ('DOENCA_RESPIRATORIA_CRONICA', 'Doença respiratória crônica',         'CONDICAO', NULL, 'PEC'),
    ('DRC',                         'Doença renal crônica',                'CONDICAO', NULL, 'PEC'),
    ('HAS',                         'Hipertensão arterial',                'CONDICAO', NULL, 'PEC'),
    ('HISTORICO_OBSTETRICO',        'Histórico obstétrico de risco',       'CONDICAO', NULL, 'PEC'),
    ('HIV',                         'HIV',                                 'CONDICAO', NULL, 'PEC / SINAN'),
    ('IMUNOSSUPRESSAO',             'Imunossupressão',                     'CONDICAO', NULL, 'PEC'),
    ('OBESIDADE',                   'Obesidade',                           'CONDICAO', NULL, 'PEC'),
    ('REVASCULARIZACAO',            'Revascularização prévia',             'CONDICAO', NULL, 'PEC'),
    ('TABAGISMO',                   'Tabagismo',                           'CONDICAO', NULL, 'PEC');

-- GESTACAO
INSERT INTO fator (codigo, nome, tipo, validade_dias, fonte) VALUES
    ('DMG',                  'Diabetes mellitus gestacional', 'GESTACAO', NULL, 'PEC'),
    ('DMG_DESCOMPENSADA',    'DMG descompensada',             'GESTACAO', NULL, 'SIT 10.6'),
    ('ECLAMPSIA',            'Eclâmpsia / convulsão',         'GESTACAO', NULL, 'PEC'),
    ('GESTANTE',             'Gestante',                      'GESTACAO', NULL, 'PEC'),
    ('HAS_CRONICA_GESTACAO', 'HAS crônica na gestação',       'GESTACAO', NULL, 'PEC'),
    ('PRE_ECLAMPSIA',        'Pré-eclâmpsia',                 'GESTACAO', NULL, 'PEC'),
    ('PUERPERA',             'Puérpera (até 42 dias)',        'GESTACAO', 42,   'SIT');

-- PROCESSO
INSERT INTO fator (codigo, nome, tipo, validade_dias, fonte) VALUES
    ('BAAR_PERSISTENTE', 'BAAR positivo no 2º/4º mês', 'PROCESSO', NULL, 'GAL'),
    ('FALTOSO_TDO',      'Faltoso de TDO',             'PROCESSO', 30,   'SIT / CICLOM');

-- PSICOLOGICO
INSERT INTO fator (codigo, nome, tipo, validade_dias, fonte) VALUES
    ('ANSIEDADE',             'Ansiedade',             'PSICOLOGICO', NULL, 'PEC / SIT'),
    ('DEPRESSAO',             'Depressão',             'PSICOLOGICO', NULL, 'PEC / SIT'),
    ('LIMITACAO_INTELECTUAL', 'Limitação intelectual', 'PSICOLOGICO', NULL, 'PEC'),
    ('TRANSTORNO_MENTAL',     'Transtorno mental',     'PSICOLOGICO', NULL, 'PEC');

-- RISCO_CV
INSERT INTO fator (codigo, nome, tipo, validade_dias, fonte) VALUES
    ('RCV_ALTO',       'Risco cardiovascular alto (HEARTS)',       'RISCO_CV', 365, 'PEC 5.6 HEARTS'),
    ('RCV_MUITO_ALTO', 'Risco cardiovascular muito alto (HEARTS)', 'RISCO_CV', 365, 'PEC 5.6 HEARTS');

-- SINAL
INSERT INTO fator (codigo, nome, tipo, validade_dias, fonte) VALUES
    ('ACANTOSE_NIGRICANS', 'Acantose nigricans',           'SINAL', NULL, NULL),
    ('ARRITMIA',           'Arritmia',                     'SINAL', 15,   NULL),
    ('CAQUEXIA',           'Caquexia',                     'SINAL', 30,   NULL),
    ('CIANOSE',            'Cianose',                      'SINAL', 15,   NULL),
    ('CONVULSAO',          'Convulsão',                    'SINAL', 15,   NULL),
    ('DEFICIT_MOTOR',      'Déficit motor',                'SINAL', 15,   NULL),
    ('EDEMA_DISCRETO',     'Edema discreto',               'SINAL', 15,   NULL),
    ('EDEMA_MMII',         'Edema de membros inferiores',  'SINAL', 15,   NULL),
    ('EMAGRECIMENTO_10',   'Emagrecimento > 10%',          'SINAL', 30,   NULL),
    ('EMAGRECIMENTO_5_10', 'Emagrecimento 5–10%',          'SINAL', 30,   NULL),
    ('HIPOTENSAO',         'Hipotensão sintomática',       'SINAL', 15,   NULL),
    ('OLIGURIA',           'Oligúria',                     'SINAL', 15,   NULL),
    ('QUEDA_SPO2_MARCHA',  'Queda > 3% da SpO2 na marcha', 'SINAL', 15,   NULL),
    ('TAQUICARDIA',        'Taquicardia',                  'SINAL', 15,   NULL),
    ('TAQUIPNEIA',         'Taquipneia / hálito cetônico', 'SINAL', 15,   NULL);

-- SINTOMA
INSERT INTO fator (codigo, nome, tipo, validade_dias, fonte) VALUES
    ('ANGINA_ESTAVEL',           'Angina estável',                             'SINTOMA', 15, NULL),
    ('ANGINA_INSTAVEL',          'Angina instável',                            'SINTOMA', 15, NULL),
    ('ANOSMIA_AGEUSIA',          'Anosmia / ageusia',                          'SINTOMA', 15, NULL),
    ('CEFALEIA_INTENSA',         'Cefaleia intensa',                           'SINTOMA', 15, NULL),
    ('CEFALEIA_MODERADA',        'Cefaleia moderada',                          'SINTOMA', 15, NULL),
    ('CEFALEIA_OCASIONAL',       'Cefaleia ocasional',                         'SINTOMA', 15, NULL),
    ('CONFUSAO_MENTAL',          'Confusão / alteração do estado mental',      'SINTOMA', 15, NULL),
    ('CORIZA',                   'Coriza',                                     'SINTOMA', 15, NULL),
    ('DESCONFORTO_RESPIRATORIO', 'Desconforto respiratório',                   'SINTOMA', 15, NULL),
    ('DISPNEIA_LEVE',            'Dispneia leve / ao esforço',                 'SINTOMA', 15, NULL),
    ('DISPNEIA_MODERADA',        'Dispneia moderada',                          'SINTOMA', 15, NULL),
    ('DISPNEIA_REPOUSO',         'Dispneia em repouso / ao mínimo esforço',    'SINTOMA', 15, NULL),
    ('DISTURBIO_VISUAL',         'Distúrbios visuais',                         'SINTOMA', 15, NULL),
    ('DOR_ABDOMINAL',            'Dor abdominal',                              'SINTOMA', 15, NULL),
    ('DOR_EPIGASTRICA',          'Dor epigástrica',                            'SINTOMA', 15, NULL),
    ('DOR_TORACICA',             'Dor torácica',                               'SINTOMA', 15, NULL),
    ('FADIGA',                   'Fadiga',                                     'SINTOMA', 15, NULL),
    ('FEBRE_38_5_2_DIAS',        'Febre >= 38,5 °C por > 2 dias',              'SINTOMA', 15, NULL),
    ('FEBRE_ALTA_PERSISTENTE',   'Febre alta persistente',                     'SINTOMA', 15, NULL),
    ('FEBRE_VESPERTINA',         'Febre vespertina',                           'SINTOMA', 15, NULL),
    ('HEMOPTISE',                'Hemoptise',                                  'SINTOMA', 15, NULL),
    ('HEMOPTISE_ABUNDANTE',      'Hemoptise abundante',                        'SINTOMA', 15, NULL),
    ('ITU_VAGINOSE_REPETICAO',   'ITU / vaginose de repetição',                'SINTOMA', 90, NULL),
    ('MF_AUSENTES',              'Movimentos fetais ausentes / redução grave', 'SINTOMA', 15, NULL),
    ('NAUSEAS',                  'Náuseas sem desidratação',                   'SINTOMA', 15, NULL),
    ('NUCALGIA_INTENSA',         'Nucalgia intensa',                           'SINTOMA', 15, NULL),
    ('PALPITACOES',              'Palpitações',                                'SINTOMA', 15, NULL),
    ('POLIDIPSIA',               'Polidipsia',                                 'SINTOMA', 15, NULL),
    ('POLIFAGIA',                'Polifagia',                                  'SINTOMA', 15, NULL),
    ('POLIURIA',                 'Poliúria',                                   'SINTOMA', 15, NULL),
    ('PROSTRACAO',               'Prostração',                                 'SINTOMA', 15, NULL),
    ('REDUCAO_ACENTUADA_MF',     'Redução acentuada de movimentos fetais',     'SINTOMA', 15, NULL),
    ('REDUCAO_LEVE_MF',          'Redução leve de movimentos fetais',          'SINTOMA', 15, NULL),
    ('SONOLENCIA',               'Sonolência',                                 'SINTOMA', 15, NULL),
    ('SUDORESE_NOTURNA',         'Sudorese noturna ocasional',                 'SINTOMA', 15, NULL),
    ('SUDORESE_PROFUSA',         'Sudorese profusa',                           'SINTOMA', 15, NULL),
    ('TOSSE',                    'Tosse',                                      'SINTOMA', 15, NULL),
    ('TOSSE_3_SEMANAS',          'Tosse > 3 semanas',                          'SINTOMA', 15, NULL),
    ('TOSSE_OCASIONAL',          'Tosse ocasional (< 3 semanas)',              'SINTOMA', 15, NULL),
    ('TOSSE_PERSISTENTE',        'Tosse persistente',                          'SINTOMA', 15, NULL),
    ('VOMITOS_PERSISTENTES',     'Vômitos persistentes / desidratação',        'SINTOMA', 15, NULL);

-- SOCIAL
INSERT INTO fator (codigo, nome, tipo, validade_dias, fonte) VALUES
    ('ANALFABETISMO',          'Analfabetismo',                         'SOCIAL', NULL, 'SIT seção 8'),
    ('BAIXA_ESCOLARIDADE',     'Baixa escolaridade',                    'SOCIAL', NULL, 'SIT seção 8'),
    ('BAIXA_RENDA',            'Baixa renda',                           'SOCIAL', NULL, 'SIT seção 8 (CONFIRMAR nível)'),
    ('DESEMPREGO',             'Desemprego / não trabalha',             'SOCIAL', NULL, 'SIT seção 8'),
    ('DIFICULDADE_TRANSPORTE', 'Dificuldade de transporte',             'SOCIAL', NULL, 'SIT seção 8'),
    ('EXTREMA_POBREZA',        'Extrema pobreza',                       'SOCIAL', NULL, 'SIT seção 8'),
    ('ISOLAMENTO_SOCIAL',      'Isolamento social / sem rede de apoio', 'SOCIAL', NULL, 'SIT seção 8'),
    ('MORADIA_PRECARIA',       'Moradia precária / sem saneamento',     'SOCIAL', NULL, 'SIT seção 8 (CONFIRMAR nível)'),
    ('RISCO_ALIMENTAR',        'Risco / insegurança alimentar',         'SOCIAL', NULL, 'SIT seção 8'),
    ('SITUACAO_DE_RUA',        'Situação de rua',                       'SOCIAL', NULL, 'SIT seção 8');

-- TRATAMENTO
INSERT INTO fator (codigo, nome, tipo, validade_dias, fonte) VALUES
    ('USO_ANTIDIABETICO_ORAL', 'Uso de antidiabético oral', 'TRATAMENTO', NULL, 'PEC prescrição / SIT'),
    ('USO_INSULINA',           'Uso de insulina',           'TRATAMENTO', NULL, 'PEC prescrição / SIT');

-- -----------------------------------------------------------------------------
-- Grupos de fatores usados pelas regras
-- -----------------------------------------------------------------------------
INSERT INTO grupo_fator (grupo, fator) VALUES
    ('ALARME_HAS',             'ANGINA_INSTAVEL'),
    ('ALARME_HAS',             'ARRITMIA'),
    ('ALARME_HAS',             'CEFALEIA_INTENSA'),
    ('ALARME_HAS',             'CONFUSAO_MENTAL'),
    ('ALARME_HAS',             'DEFICIT_MOTOR'),
    ('ALARME_HAS',             'DESCONFORTO_RESPIRATORIO'),
    ('ALARME_HAS',             'DISTURBIO_VISUAL'),
    ('ALARME_HAS',             'DOR_TORACICA'),
    ('ALARME_HAS',             'HIPOTENSAO'),
    ('ALARME_HAS',             'SONOLENCIA'),
    ('ALARME_HAS',             'TAQUICARDIA'),
    ('BARREIRA_GRAVE',         'ANALFABETISMO'),
    ('BARREIRA_GRAVE',         'DESEMPREGO'),
    ('BARREIRA_GRAVE',         'EXTREMA_POBREZA'),
    ('BARREIRA_GRAVE',         'ISOLAMENTO_SOCIAL'),
    ('BARREIRA_GRAVE',         'SITUACAO_DE_RUA'),
    ('BARREIRA_MODERADA',      'BAIXA_ESCOLARIDADE'),
    ('BARREIRA_MODERADA',      'BAIXA_RENDA'),
    ('BARREIRA_MODERADA',      'DIFICULDADE_TRANSPORTE'),
    ('BARREIRA_MODERADA',      'MORADIA_PRECARIA'),
    ('BARREIRA_MODERADA',      'RISCO_ALIMENTAR'),
    ('CRITICO_COVID',          'CONFUSAO_MENTAL'),
    ('CRITICO_COVID',          'QUEDA_SPO2_MARCHA'),
    ('CRITICO_PNAR',           'CONVULSAO'),
    ('CRITICO_PNAR',           'ECLAMPSIA'),
    ('CRITICO_PNAR',           'MF_AUSENTES'),
    ('CRITICO_TB',             'CONFUSAO_MENTAL'),
    ('CRITICO_TB',             'DISPNEIA_REPOUSO'),
    ('CRITICO_TB',             'FEBRE_ALTA_PERSISTENTE'),
    ('CRITICO_TB',             'HEMOPTISE_ABUNDANTE'),
    ('DESCOMPENSACAO_DM',      'ITU_VAGINOSE_REPETICAO'),
    ('DESCOMPENSACAO_DM',      'POLIDIPSIA'),
    ('DESCOMPENSACAO_DM',      'POLIFAGIA'),
    ('DESCOMPENSACAO_DM',      'POLIURIA'),
    ('FARMACO_DM',             'USO_ANTIDIABETICO_ORAL'),
    ('FARMACO_DM',             'USO_INSULINA'),
    ('FATOR_RISCO_CRONICO',    'ALCOOLISMO'),
    ('FATOR_RISCO_CRONICO',    'DISLIPIDEMIA'),
    ('FATOR_RISCO_CRONICO',    'OBESIDADE'),
    ('FATOR_RISCO_CRONICO',    'TABAGISMO'),
    ('GESTACAO',               'DMG'),
    ('GESTACAO',               'ECLAMPSIA'),
    ('GESTACAO',               'GESTANTE'),
    ('GESTACAO',               'HAS_CRONICA_GESTACAO'),
    ('GESTACAO',               'PRE_ECLAMPSIA'),
    ('GESTACAO',               'PUERPERA'),
    ('GESTACAO_ROTEAMENTO',    'DMG'),
    ('GESTACAO_ROTEAMENTO',    'ECLAMPSIA'),
    ('GESTACAO_ROTEAMENTO',    'HAS_CRONICA_GESTACAO'),
    ('GESTACAO_ROTEAMENTO',    'PRE_ECLAMPSIA'),
    ('GRAVE_COVID',            'CIANOSE'),
    ('GRAVE_COVID',            'DISPNEIA_REPOUSO'),
    ('GRAVE_COVID',            'DOR_TORACICA'),
    ('GRAVE_TB',               'CAQUEXIA'),
    ('GRAVE_TB',               'DISPNEIA_MODERADA'),
    ('GRAVE_TB',               'DOR_TORACICA'),
    ('GRAVE_TB',               'EMAGRECIMENTO_10'),
    ('GRAVE_TB',               'HEMOPTISE'),
    ('GRAVE_TB',               'SUDORESE_PROFUSA'),
    ('HIV',                    'HIV'),
    ('LISTA_B_COVID',          'DCV'),
    ('LISTA_B_COVID',          'DM'),
    ('LISTA_B_COVID',          'DOENCA_CROMOSSOMICA'),
    ('LISTA_B_COVID',          'DOENCA_RESPIRATORIA_CRONICA'),
    ('LISTA_B_COVID',          'DRC'),
    ('LISTA_B_COVID',          'IMUNOSSUPRESSAO'),
    ('LISTA_B_COVID',          'OBESIDADE'),
    ('LISTA_B_DM',             'AIT'),
    ('LISTA_B_DM',             'DAP'),
    ('LISTA_B_DM',             'DCV'),
    ('LISTA_B_DM',             'DOENCA_CEREBROVASCULAR'),
    ('LISTA_B_DM',             'DRC'),
    ('LISTA_B_DM',             'HAS'),
    ('LISTA_B_HAS',            'AIT'),
    ('LISTA_B_HAS',            'ALCOOLISMO'),
    ('LISTA_B_HAS',            'DAP'),
    ('LISTA_B_HAS',            'DCV'),
    ('LISTA_B_HAS',            'DM'),
    ('LISTA_B_HAS',            'DOENCA_CEREBROVASCULAR'),
    ('LISTA_B_HAS',            'DRC'),
    ('LISTA_B_HAS',            'HVE'),
    ('LISTA_B_HAS',            'RETINOPATIA'),
    ('LISTA_B_HAS',            'REVASCULARIZACAO'),
    ('LISTA_B_PNAR',           'DCV'),
    ('LISTA_B_PNAR',           'DM'),
    ('LISTA_B_PNAR',           'DRC'),
    ('LISTA_B_PNAR',           'HISTORICO_OBSTETRICO'),
    ('LISTA_B_PNAR',           'HIV'),
    ('LISTA_B_TB',             'DCV'),
    ('LISTA_B_TB',             'DM'),
    ('LISTA_B_TB',             'DRC'),
    ('LOA_DM',                 'AMPUTACAO'),
    ('LOA_DM',                 'NEFROPATIA_DIABETICA'),
    ('LOA_DM',                 'NEUROPATIA_DIABETICA'),
    ('LOA_DM',                 'PE_DIABETICO'),
    ('LOA_DM',                 'RETINOPATIA'),
    ('MODERADO_COVID',         'DISPNEIA_LEVE'),
    ('MODERADO_COVID',         'FEBRE_38_5_2_DIAS'),
    ('MODERADO_COVID',         'PROSTRACAO'),
    ('MODERADO_COVID',         'TOSSE_PERSISTENTE'),
    ('MODERADO_PNAR',          'CEFALEIA_OCASIONAL'),
    ('MODERADO_PNAR',          'EDEMA_MMII'),
    ('MODERADO_PNAR',          'REDUCAO_LEVE_MF'),
    ('MODERADO_TB',            'EMAGRECIMENTO_5_10'),
    ('MODERADO_TB',            'FADIGA'),
    ('MODERADO_TB',            'FEBRE_VESPERTINA'),
    ('MODERADO_TB',            'SUDORESE_NOTURNA'),
    ('MODERADO_TB',            'TOSSE_3_SEMANAS'),
    ('PSICOLOGICO',            'ANSIEDADE'),
    ('PSICOLOGICO',            'DEPRESSAO'),
    ('PSICOLOGICO',            'LIMITACAO_INTELECTUAL'),
    ('PSICOLOGICO',            'TRANSTORNO_MENTAL'),
    ('SINAIS_GRAVES_PNAR',     'CEFALEIA_INTENSA'),
    ('SINAIS_GRAVES_PNAR',     'DISTURBIO_VISUAL'),
    ('SINAIS_GRAVES_PNAR',     'DMG_DESCOMPENSADA'),
    ('SINAIS_GRAVES_PNAR',     'DOR_EPIGASTRICA'),
    ('SINAIS_GRAVES_PNAR',     'OLIGURIA'),
    ('SINAIS_GRAVES_PNAR',     'REDUCAO_ACENTUADA_MF'),
    ('SINTOMAS_AGUDOS_DM',     'CONFUSAO_MENTAL'),
    ('SINTOMAS_AGUDOS_DM',     'DOR_ABDOMINAL'),
    ('SINTOMAS_AGUDOS_DM',     'SONOLENCIA'),
    ('SINTOMAS_AGUDOS_DM',     'TAQUIPNEIA'),
    ('SINTOMAS_AGUDOS_DM',     'VOMITOS_PERSISTENTES'),
    ('SINTOMAS_MODERADOS_HAS', 'ANGINA_ESTAVEL'),
    ('SINTOMAS_MODERADOS_HAS', 'CEFALEIA_MODERADA'),
    ('SINTOMAS_MODERADOS_HAS', 'NUCALGIA_INTENSA'),
    ('SINTOMAS_MODERADOS_HAS', 'PALPITACOES');

-- -----------------------------------------------------------------------------
-- Tradução CID-10 / CIAP-2 (Problemas e Condições do PEC) -> fator, por prefixo
-- -----------------------------------------------------------------------------
INSERT INTO fator_codigo_clinico (sistema, prefixo, fator) VALUES
    ('CIAP2', 'K89',  'AIT'),
    ('CID10', 'G45',  'AIT'),
    ('CIAP2', 'P15',  'ALCOOLISMO'),
    ('CIAP2', 'P16',  'ALCOOLISMO'),
    ('CID10', 'F10',  'ALCOOLISMO'),
    ('CID10', 'Z894', 'AMPUTACAO'),
    ('CID10', 'Z895', 'AMPUTACAO'),
    ('CID10', 'Z896', 'AMPUTACAO'),
    ('CID10', 'Z897', 'AMPUTACAO'),
    ('CIAP2', 'P74',  'ANSIEDADE'),
    ('CID10', 'F41',  'ANSIEDADE'),
    ('CIAP2', 'K92',  'DAP'),
    ('CID10', 'I70',  'DAP'),
    ('CID10', 'I73',  'DAP'),
    ('CIAP2', 'K74',  'DCV'),
    ('CIAP2', 'K75',  'DCV'),
    ('CIAP2', 'K76',  'DCV'),
    ('CIAP2', 'K77',  'DCV'),
    ('CID10', 'I20',  'DCV'),
    ('CID10', 'I21',  'DCV'),
    ('CID10', 'I22',  'DCV'),
    ('CID10', 'I23',  'DCV'),
    ('CID10', 'I24',  'DCV'),
    ('CID10', 'I25',  'DCV'),
    ('CID10', 'I50',  'DCV'),
    ('CIAP2', 'P76',  'DEPRESSAO'),
    ('CID10', 'F32',  'DEPRESSAO'),
    ('CID10', 'F33',  'DEPRESSAO'),
    ('CIAP2', 'T93',  'DISLIPIDEMIA'),
    ('CID10', 'E78',  'DISLIPIDEMIA'),
    ('CIAP2', 'T89',  'DM'),
    ('CIAP2', 'T90',  'DM'),
    ('CID10', 'E10',  'DM'),
    ('CID10', 'E11',  'DM'),
    ('CID10', 'E12',  'DM'),
    ('CID10', 'E13',  'DM'),
    ('CID10', 'E14',  'DM'),
    ('CIAP2', 'W85',  'DMG'),
    ('CID10', 'O24',  'DMG'),
    ('CIAP2', 'K90',  'DOENCA_CEREBROVASCULAR'),
    ('CIAP2', 'K91',  'DOENCA_CEREBROVASCULAR'),
    ('CID10', 'I60',  'DOENCA_CEREBROVASCULAR'),
    ('CID10', 'I61',  'DOENCA_CEREBROVASCULAR'),
    ('CID10', 'I62',  'DOENCA_CEREBROVASCULAR'),
    ('CID10', 'I63',  'DOENCA_CEREBROVASCULAR'),
    ('CID10', 'I64',  'DOENCA_CEREBROVASCULAR'),
    ('CID10', 'I69',  'DOENCA_CEREBROVASCULAR'),
    ('CID10', 'Q90',  'DOENCA_CROMOSSOMICA'),
    ('CID10', 'Q91',  'DOENCA_CROMOSSOMICA'),
    ('CID10', 'Q92',  'DOENCA_CROMOSSOMICA'),
    ('CID10', 'Q93',  'DOENCA_CROMOSSOMICA'),
    ('CID10', 'Q96',  'DOENCA_CROMOSSOMICA'),
    ('CID10', 'Q97',  'DOENCA_CROMOSSOMICA'),
    ('CID10', 'Q98',  'DOENCA_CROMOSSOMICA'),
    ('CID10', 'Q99',  'DOENCA_CROMOSSOMICA'),
    ('CIAP2', 'R95',  'DOENCA_RESPIRATORIA_CRONICA'),
    ('CIAP2', 'R96',  'DOENCA_RESPIRATORIA_CRONICA'),
    ('CID10', 'J44',  'DOENCA_RESPIRATORIA_CRONICA'),
    ('CID10', 'J45',  'DOENCA_RESPIRATORIA_CRONICA'),
    ('CID10', 'J47',  'DOENCA_RESPIRATORIA_CRONICA'),
    ('CID10', 'J84',  'DOENCA_RESPIRATORIA_CRONICA'),
    ('CIAP2', 'U99',  'DRC'),
    ('CID10', 'N18',  'DRC'),
    ('CID10', 'O15',  'ECLAMPSIA'),
    ('CIAP2', 'W78',  'GESTANTE'),
    ('CIAP2', 'W84',  'GESTANTE'),
    ('CID10', 'Z321', 'GESTANTE'),
    ('CID10', 'Z33',  'GESTANTE'),
    ('CID10', 'Z34',  'GESTANTE'),
    ('CID10', 'Z35',  'GESTANTE'),
    ('CIAP2', 'K86',  'HAS'),
    ('CIAP2', 'K87',  'HAS'),
    ('CID10', 'I10',  'HAS'),
    ('CID10', 'I11',  'HAS'),
    ('CID10', 'I12',  'HAS'),
    ('CID10', 'I13',  'HAS'),
    ('CID10', 'I15',  'HAS'),
    ('CID10', 'O10',  'HAS_CRONICA_GESTACAO'),
    ('CID10', 'O11',  'HAS_CRONICA_GESTACAO'),
    ('CID10', 'N96',  'HISTORICO_OBSTETRICO'),
    ('CID10', 'Z35',  'HISTORICO_OBSTETRICO'),
    ('CIAP2', 'B90',  'HIV'),
    ('CID10', 'B20',  'HIV'),
    ('CID10', 'B21',  'HIV'),
    ('CID10', 'B22',  'HIV'),
    ('CID10', 'B23',  'HIV'),
    ('CID10', 'B24',  'HIV'),
    ('CID10', 'Z21',  'HIV'),
    ('CID10', 'I517', 'HVE'),
    ('CID10', 'D80',  'IMUNOSSUPRESSAO'),
    ('CID10', 'D81',  'IMUNOSSUPRESSAO'),
    ('CID10', 'D82',  'IMUNOSSUPRESSAO'),
    ('CID10', 'D83',  'IMUNOSSUPRESSAO'),
    ('CID10', 'D84',  'IMUNOSSUPRESSAO'),
    ('CIAP2', 'P85',  'LIMITACAO_INTELECTUAL'),
    ('CID10', 'F70',  'LIMITACAO_INTELECTUAL'),
    ('CID10', 'F71',  'LIMITACAO_INTELECTUAL'),
    ('CID10', 'F72',  'LIMITACAO_INTELECTUAL'),
    ('CID10', 'F73',  'LIMITACAO_INTELECTUAL'),
    ('CID10', 'F78',  'LIMITACAO_INTELECTUAL'),
    ('CID10', 'F79',  'LIMITACAO_INTELECTUAL'),
    ('CID10', 'E102', 'NEFROPATIA_DIABETICA'),
    ('CID10', 'E112', 'NEFROPATIA_DIABETICA'),
    ('CID10', 'E142', 'NEFROPATIA_DIABETICA'),
    ('CID10', 'N083', 'NEFROPATIA_DIABETICA'),
    ('CID10', 'E104', 'NEUROPATIA_DIABETICA'),
    ('CID10', 'E114', 'NEUROPATIA_DIABETICA'),
    ('CID10', 'E144', 'NEUROPATIA_DIABETICA'),
    ('CID10', 'G632', 'NEUROPATIA_DIABETICA'),
    ('CIAP2', 'T82',  'OBESIDADE'),
    ('CID10', 'E66',  'OBESIDADE'),
    ('CID10', 'E105', 'PE_DIABETICO'),
    ('CID10', 'E115', 'PE_DIABETICO'),
    ('CID10', 'E145', 'PE_DIABETICO'),
    ('CIAP2', 'W81',  'PRE_ECLAMPSIA'),
    ('CID10', 'O14',  'PRE_ECLAMPSIA'),
    ('CIAP2', 'F83',  'RETINOPATIA'),
    ('CID10', 'E103', 'RETINOPATIA'),
    ('CID10', 'E113', 'RETINOPATIA'),
    ('CID10', 'E143', 'RETINOPATIA'),
    ('CID10', 'H350', 'RETINOPATIA'),
    ('CID10', 'H360', 'RETINOPATIA'),
    ('CID10', 'Z951', 'REVASCULARIZACAO'),
    ('CID10', 'Z955', 'REVASCULARIZACAO'),
    ('CIAP2', 'P17',  'TABAGISMO'),
    ('CID10', 'F17',  'TABAGISMO'),
    ('CID10', 'Z720', 'TABAGISMO'),
    ('CIAP2', 'P72',  'TRANSTORNO_MENTAL'),
    ('CIAP2', 'P73',  'TRANSTORNO_MENTAL'),
    ('CID10', 'F20',  'TRANSTORNO_MENTAL'),
    ('CID10', 'F21',  'TRANSTORNO_MENTAL'),
    ('CID10', 'F22',  'TRANSTORNO_MENTAL'),
    ('CID10', 'F23',  'TRANSTORNO_MENTAL'),
    ('CID10', 'F24',  'TRANSTORNO_MENTAL'),
    ('CID10', 'F25',  'TRANSTORNO_MENTAL'),
    ('CID10', 'F28',  'TRANSTORNO_MENTAL'),
    ('CID10', 'F29',  'TRANSTORNO_MENTAL'),
    ('CID10', 'F31',  'TRANSTORNO_MENTAL');

-- =============================================================================
-- Matriz HAS v2 (id 1) · capítulo 8.1
-- =============================================================================
-- A · Criticidade clínica (vale o nível mais grave)
INSERT INTO criterio (id, matriz_id, dimensao, grupo, nivel, pontos, descricao) VALUES
    (1, 1, 'A', 'A', 'Leve',     1, 'Estágio 1 (PAS 140–159 e/ou PAD 90–99) ou assintomático / sintomas inespecíficos'),
    (2, 1, 'A', 'A', 'Moderado', 2, 'Estágio 2 (média das 3 últimas: PAS >= 160 e/ou PAD >= 100) ou palpitações, cefaleia moderada, nucalgia intensa, angina estável'),
    (3, 1, 'A', 'A', 'Grave',    4, 'Estágio 3: PAS >= 180 e/ou PAD >= 110 (última ou pior em 72 h)'),
    (4, 1, 'A', 'A', 'Crítico',  6, 'Estágio 3+: >= 180/110 com sintomas de alarme / LOA');

-- B · Vulnerabilidade clínica (vale o nível mais grave)
INSERT INTO criterio (id, matriz_id, dimensao, grupo, nivel, pontos, descricao) VALUES
    (5, 1, 'B', 'B', '1 doença crônica controlada',              1, 'Dislipidemia, tabagismo, alcoolismo, obesidade'),
    (6, 1, 'B', 'B', 'Mais de 1 doença crônica ou complicações', 3, 'Lista B da matriz HAS ou 2+ fatores de risco crônicos'),
    (7, 1, 'B', 'B', 'Condição aguda recente',                   5, '2 consultas de urgência e/ou 1 internação nos últimos 6 meses');

-- C · Barreiras e fragilidade (vale o nível mais grave)
INSERT INTO criterio (id, matriz_id, dimensao, grupo, nivel, pontos, descricao) VALUES
    (8, 1, 'C', 'C', 'Barreiras moderadas', 2, 'Dificuldade de transporte, baixa escolaridade, risco alimentar'),
    (9, 1, 'C', 'C', 'Barreiras graves',    4, 'Isolamento social, extrema pobreza, analfabetismo, situação de rua, desemprego');

-- D · Risco comportamental / adesão, a partir do 2º contato (vale o nível mais grave)
INSERT INTO criterio (id, matriz_id, dimensao, grupo, nivel, pontos, descricao) VALUES
    (10, 1, 'D', 'D', 'Adesão parcial',              2, '50–79% das orientações cumpridas'),
    (11, 1, 'D', 'D', 'Falta de adesão ou abandono', 4, '< 50% das orientações cumpridas ou autocuidado comprometido (seção 13)');

-- E · Fatores customizáveis (um grupo por fator: os grupos se somam)
INSERT INTO criterio (id, matriz_id, dimensao, grupo, nivel, pontos, descricao) VALUES
    (12, 1, 'E', 'E_HEARTS',      'HEARTS alto',          3, 'Risco cardiovascular alto (HEARTS) – CONFIRMAR'),
    (13, 1, 'E', 'E_HEARTS',      'HEARTS muito alto',    5, 'Risco cardiovascular muito alto (HEARTS) – CONFIRMAR'),
    (14, 1, 'E', 'E_IDADE',       'Idade >= 60 anos',     2, 'Idade >= 60 anos'),
    (15, 1, 'E', 'E_PSICOLOGICO', 'Fatores psicológicos', 2, 'Ansiedade, depressão, transtornos mentais, limitação intelectual');

-- Gatilhos (sem pontos)
INSERT INTO gatilho (id, matriz_id, codigo, descricao, efeito, prazo_horas, linha_destino) VALUES
    (1, 1, 'HIPERDIA_160_100', 'Alerta HIPERDIA >= 160/100: avaliação na APS em até 72 h (sem pontos extras)',        'NAVEGACAO_APS', 72, NULL),
    (2, 1, 'HAS_PESO_EDEMA',   'Ganho > 2 kg/semana ou edema de MMII: avaliação na APS em até 72 h',                  'NAVEGACAO_APS', 72, NULL),
    (3, 1, 'ROTEAMENTO_PNAR',  'Gestante com HAS crônica (O10/O11), DMG (O24) ou pré-eclâmpsia: vale 0 ponto na HAS', 'ROTEAMENTO',    72, 'PNAR');

-- Regras da matriz HAS (regras do mesmo critério/gatilho: OU)
INSERT INTO regra (id, criterio_id, gatilho_id, descricao) VALUES
    (1,  1,    NULL, 'sempre (piso da dimensão)'),
    (2,  2,    NULL, 'PAS média das 3 últimas (até 180 dias) >= 160'),
    (3,  2,    NULL, 'PAD média das 3 últimas (até 180 dias) >= 100'),
    (4,  2,    NULL, 'algum fator do grupo SINTOMAS_MODERADOS_HAS'),
    (5,  3,    NULL, 'PAS última leitura (até 180 dias) >= 180'),
    (6,  3,    NULL, 'PAS pior leitura em 72 h >= 180'),
    (7,  3,    NULL, 'PAD última leitura (até 180 dias) >= 110'),
    (8,  3,    NULL, 'PAD pior leitura em 72 h >= 110'),
    (9,  4,    NULL, 'PAS pior leitura em 72 h >= 180 E algum fator do grupo ALARME_HAS'),
    (10, 4,    NULL, 'PAD pior leitura em 72 h >= 110 E algum fator do grupo ALARME_HAS'),
    (11, 5,    NULL, 'algum fator do grupo FATOR_RISCO_CRONICO'),
    (12, 6,    NULL, 'algum fator do grupo LISTA_B_HAS'),
    (13, 6,    NULL, 'nº de fatores do grupo FATOR_RISCO_CRONICO >= 2'),
    (14, 7,    NULL, 'nº de URGENCIA em 180 dias >= 2'),
    (15, 7,    NULL, 'nº de INTERNACAO em 180 dias >= 1'),
    (16, 8,    NULL, 'algum fator do grupo BARREIRA_MODERADA'),
    (17, 9,    NULL, 'algum fator do grupo BARREIRA_GRAVE'),
    (18, 10,   NULL, 'adesão % >= 50 E adesão % < 80'),
    (19, 11,   NULL, 'adesão % < 50'),
    (20, 11,   NULL, 'fator AUTOCUIDADO_COMPROMETIDO'),
    (21, 12,   NULL, 'fator RCV_ALTO'),
    (22, 13,   NULL, 'fator RCV_MUITO_ALTO'),
    (23, 14,   NULL, 'idade >= 60'),
    (24, 15,   NULL, 'algum fator do grupo PSICOLOGICO'),
    (25, NULL, 1,    'PAS média das 3 últimas (até 180 dias) >= 160'),
    (26, NULL, 1,    'PAD média das 3 últimas (até 180 dias) >= 100'),
    (27, NULL, 2,    'PESO aumento (absoluto) em 7 dias > 2'),
    (28, NULL, 2,    'fator EDEMA_MMII'),
    (29, NULL, 3,    'algum fator do grupo GESTACAO_ROTEAMENTO');

-- Condições das regras da matriz HAS (condições da mesma regra: E)
INSERT INTO regra_condicao (id, regra_id, tipo, fator, grupo_fator, medicao, agregacao, n_leituras, janela_horas, evento, direcao, unidade, operador, v1, v2, negar) VALUES
    (1,  1,  'SEMPRE',           NULL,                       NULL,                     NULL,   NULL,            NULL, NULL, NULL,         NULL,      NULL,  NULL, NULL, NULL, false),
    (2,  2,  'MEDICAO',          NULL,                       NULL,                     'PAS',  'MEDIA_ULTIMAS', 3,    4320, NULL,         NULL,      NULL,  '>=', 160,  NULL, false),
    (3,  3,  'MEDICAO',          NULL,                       NULL,                     'PAD',  'MEDIA_ULTIMAS', 3,    4320, NULL,         NULL,      NULL,  '>=', 100,  NULL, false),
    (4,  4,  'FATOR',            NULL,                       'SINTOMAS_MODERADOS_HAS', NULL,   NULL,            NULL, NULL, NULL,         NULL,      NULL,  NULL, NULL, NULL, false),
    (5,  5,  'MEDICAO',          NULL,                       NULL,                     'PAS',  'ULTIMA',        NULL, 4320, NULL,         NULL,      NULL,  '>=', 180,  NULL, false),
    (6,  6,  'MEDICAO',          NULL,                       NULL,                     'PAS',  'PIOR',          NULL, 72,   NULL,         NULL,      NULL,  '>=', 180,  NULL, false),
    (7,  7,  'MEDICAO',          NULL,                       NULL,                     'PAD',  'ULTIMA',        NULL, 4320, NULL,         NULL,      NULL,  '>=', 110,  NULL, false),
    (8,  8,  'MEDICAO',          NULL,                       NULL,                     'PAD',  'PIOR',          NULL, 72,   NULL,         NULL,      NULL,  '>=', 110,  NULL, false),
    (9,  9,  'MEDICAO',          NULL,                       NULL,                     'PAS',  'PIOR',          NULL, 72,   NULL,         NULL,      NULL,  '>=', 180,  NULL, false),
    (10, 9,  'FATOR',            NULL,                       'ALARME_HAS',             NULL,   NULL,            NULL, NULL, NULL,         NULL,      NULL,  NULL, NULL, NULL, false),
    (11, 10, 'MEDICAO',          NULL,                       NULL,                     'PAD',  'PIOR',          NULL, 72,   NULL,         NULL,      NULL,  '>=', 110,  NULL, false),
    (12, 10, 'FATOR',            NULL,                       'ALARME_HAS',             NULL,   NULL,            NULL, NULL, NULL,         NULL,      NULL,  NULL, NULL, NULL, false),
    (13, 11, 'FATOR',            NULL,                       'FATOR_RISCO_CRONICO',    NULL,   NULL,            NULL, NULL, NULL,         NULL,      NULL,  NULL, NULL, NULL, false),
    (14, 12, 'FATOR',            NULL,                       'LISTA_B_HAS',            NULL,   NULL,            NULL, NULL, NULL,         NULL,      NULL,  NULL, NULL, NULL, false),
    (15, 13, 'CONTAGEM_FATORES', NULL,                       'FATOR_RISCO_CRONICO',    NULL,   NULL,            NULL, NULL, NULL,         NULL,      NULL,  '>=', 2,    NULL, false),
    (16, 14, 'EVENTO',           NULL,                       NULL,                     NULL,   NULL,            NULL, 4320, 'URGENCIA',   NULL,      NULL,  '>=', 2,    NULL, false),
    (17, 15, 'EVENTO',           NULL,                       NULL,                     NULL,   NULL,            NULL, 4320, 'INTERNACAO', NULL,      NULL,  '>=', 1,    NULL, false),
    (18, 16, 'FATOR',            NULL,                       'BARREIRA_MODERADA',      NULL,   NULL,            NULL, NULL, NULL,         NULL,      NULL,  NULL, NULL, NULL, false),
    (19, 17, 'FATOR',            NULL,                       'BARREIRA_GRAVE',         NULL,   NULL,            NULL, NULL, NULL,         NULL,      NULL,  NULL, NULL, NULL, false),
    (20, 18, 'ADESAO',           NULL,                       NULL,                     NULL,   NULL,            NULL, NULL, NULL,         NULL,      NULL,  '>=', 50,   NULL, false),
    (21, 18, 'ADESAO',           NULL,                       NULL,                     NULL,   NULL,            NULL, NULL, NULL,         NULL,      NULL,  '<',  80,   NULL, false),
    (22, 19, 'ADESAO',           NULL,                       NULL,                     NULL,   NULL,            NULL, NULL, NULL,         NULL,      NULL,  '<',  50,   NULL, false),
    (23, 20, 'FATOR',            'AUTOCUIDADO_COMPROMETIDO', NULL,                     NULL,   NULL,            NULL, NULL, NULL,         NULL,      NULL,  NULL, NULL, NULL, false),
    (24, 21, 'FATOR',            'RCV_ALTO',                 NULL,                     NULL,   NULL,            NULL, NULL, NULL,         NULL,      NULL,  NULL, NULL, NULL, false),
    (25, 22, 'FATOR',            'RCV_MUITO_ALTO',           NULL,                     NULL,   NULL,            NULL, NULL, NULL,         NULL,      NULL,  NULL, NULL, NULL, false),
    (26, 23, 'IDADE',            NULL,                       NULL,                     NULL,   NULL,            NULL, NULL, NULL,         NULL,      NULL,  '>=', 60,   NULL, false),
    (27, 24, 'FATOR',            NULL,                       'PSICOLOGICO',            NULL,   NULL,            NULL, NULL, NULL,         NULL,      NULL,  NULL, NULL, NULL, false),
    (28, 25, 'MEDICAO',          NULL,                       NULL,                     'PAS',  'MEDIA_ULTIMAS', 3,    4320, NULL,         NULL,      NULL,  '>=', 160,  NULL, false),
    (29, 26, 'MEDICAO',          NULL,                       NULL,                     'PAD',  'MEDIA_ULTIMAS', 3,    4320, NULL,         NULL,      NULL,  '>=', 100,  NULL, false),
    (30, 27, 'VARIACAO_MEDICAO', NULL,                       NULL,                     'PESO', NULL,            NULL, 168,  NULL,         'AUMENTO', 'ABS', '>',  2,    NULL, false),
    (31, 28, 'FATOR',            'EDEMA_MMII',               NULL,                     NULL,   NULL,            NULL, NULL, NULL,         NULL,      NULL,  NULL, NULL, NULL, false),
    (32, 29, 'FATOR',            NULL,                       'GESTACAO_ROTEAMENTO',    NULL,   NULL,            NULL, NULL, NULL,         NULL,      NULL,  NULL, NULL, NULL, false);

-- =============================================================================
-- Matriz DM v2 (id 2) · capítulo 8.2
-- =============================================================================
-- A · Criticidade clínica (vale o nível mais grave)
INSERT INTO criterio (id, matriz_id, dimensao, grupo, nivel, pontos, descricao) VALUES
    (16, 2, 'A', 'A', 'Leve',     1, 'DM sem insulina e clinicamente estável; acantose nigricans'),
    (17, 2, 'A', 'A', 'Moderado', 2, 'Insulina sem LOA; descompensação (poliúria, polidipsia, polifagia, ITU/vaginose de repetição); perda de peso >= 5% em 6–12 meses; HbA1c 7–9%'),
    (18, 2, 'A', 'A', 'Grave',    4, 'Insulina ou DM2 com LOA (nefropatia, retinopatia, neuropatia, pé diabético, amputação); HbA1c > 9%'),
    (19, 2, 'A', 'A', 'Crítico',  6, 'Glicemia capilar > 300 mg/dL com sintomas agudos ou hipoglicemia < 54 mg/dL (última/pior em 72 h)');

-- B · Vulnerabilidade clínica (vale o nível mais grave)
INSERT INTO criterio (id, matriz_id, dimensao, grupo, nivel, pontos, descricao) VALUES
    (20, 2, 'B', 'B', '1 doença crônica controlada',              1, 'Dislipidemia, tabagismo, alcoolismo, obesidade'),
    (21, 2, 'B', 'B', 'Mais de 1 doença crônica ou complicações', 3, 'Lista B da matriz DM ou 2+ fatores de risco crônicos'),
    (22, 2, 'B', 'B', 'Condição aguda recente',                   5, '2 consultas de urgência e/ou 1 internação nos últimos 6 meses');

-- C · Barreiras e fragilidade (vale o nível mais grave)
INSERT INTO criterio (id, matriz_id, dimensao, grupo, nivel, pontos, descricao) VALUES
    (23, 2, 'C', 'C', 'Barreiras moderadas', 2, 'Dificuldade de transporte, baixa escolaridade, risco alimentar'),
    (24, 2, 'C', 'C', 'Barreiras graves',    4, 'Isolamento social, extrema pobreza, analfabetismo, situação de rua, desemprego');

-- D · Risco comportamental / adesão, a partir do 2º contato (vale o nível mais grave)
INSERT INTO criterio (id, matriz_id, dimensao, grupo, nivel, pontos, descricao) VALUES
    (25, 2, 'D', 'D', 'Adesão parcial',              2, '50–79% das orientações cumpridas'),
    (26, 2, 'D', 'D', 'Falta de adesão ou abandono', 4, '< 50% das orientações cumpridas ou autocuidado comprometido (seção 13)');

-- E · Fatores customizáveis (um grupo por fator: os grupos se somam)
INSERT INTO criterio (id, matriz_id, dimensao, grupo, nivel, pontos, descricao) VALUES
    (27, 2, 'E', 'E_IDADE',       'Idade >= 60 anos',     2, 'Idade >= 60 anos'),
    (28, 2, 'E', 'E_PSICOLOGICO', 'Fatores psicológicos', 2, 'Ansiedade, depressão, transtornos mentais, limitação intelectual');

-- Gatilhos (sem pontos)
INSERT INTO gatilho (id, matriz_id, codigo, descricao, efeito, prazo_horas, linha_destino) VALUES
    (4, 2, 'GLICEMIA_ALERTA', 'Glicemia de alerta (jejum > 200; capilar > 240 ou < 60; > 250 se <= 17 anos): navegação à APS', 'NAVEGACAO_APS', 24, NULL),
    (5, 2, 'ROTEAMENTO_PNAR', 'Gestante com DMG (O24), HAS crônica ou pré-eclâmpsia: vale 0 ponto no DM',                      'ROTEAMENTO',    72, 'PNAR');

-- Regras da matriz DM (regras do mesmo critério/gatilho: OU)
INSERT INTO regra (id, criterio_id, gatilho_id, descricao) VALUES
    (30, 16,   NULL, 'sempre (piso da dimensão)'),
    (31, 17,   NULL, 'fator USO_INSULINA'),
    (32, 17,   NULL, 'algum fator do grupo DESCOMPENSACAO_DM'),
    (33, 17,   NULL, 'PESO queda% em 365 dias >= 5'),
    (34, 17,   NULL, 'HBA1C última leitura (até 365 dias) > 7 E HBA1C última leitura (até 365 dias) <= 9'),
    (35, 18,   NULL, 'algum fator do grupo LOA_DM'),
    (36, 18,   NULL, 'HBA1C última leitura (até 365 dias) > 9'),
    (37, 19,   NULL, 'GLIC_CAPILAR pior leitura em 72 h > 300 E algum fator do grupo SINTOMAS_AGUDOS_DM'),
    (38, 19,   NULL, 'GLIC_CAPILAR pior leitura em 72 h < 54'),
    (39, 20,   NULL, 'algum fator do grupo FATOR_RISCO_CRONICO'),
    (40, 21,   NULL, 'algum fator do grupo LISTA_B_DM'),
    (41, 21,   NULL, 'nº de fatores do grupo FATOR_RISCO_CRONICO >= 2'),
    (42, 22,   NULL, 'nº de URGENCIA em 180 dias >= 2'),
    (43, 22,   NULL, 'nº de INTERNACAO em 180 dias >= 1'),
    (44, 23,   NULL, 'algum fator do grupo BARREIRA_MODERADA'),
    (45, 24,   NULL, 'algum fator do grupo BARREIRA_GRAVE'),
    (46, 25,   NULL, 'adesão % >= 50 E adesão % < 80'),
    (47, 26,   NULL, 'adesão % < 50'),
    (48, 26,   NULL, 'fator AUTOCUIDADO_COMPROMETIDO'),
    (49, 27,   NULL, 'idade >= 60'),
    (50, 28,   NULL, 'algum fator do grupo PSICOLOGICO'),
    (51, NULL, 4,    'GLIC_JEJUM última leitura (até 72 h) > 200'),
    (52, NULL, 4,    'GLIC_CAPILAR pior leitura em 72 h > 240 E idade >= 18'),
    (53, NULL, 4,    'GLIC_CAPILAR pior leitura em 72 h > 250 E idade <= 17'),
    (54, NULL, 4,    'GLIC_CAPILAR pior leitura em 72 h < 60'),
    (55, NULL, 5,    'algum fator do grupo GESTACAO_ROTEAMENTO');

-- Condições das regras da matriz DM (condições da mesma regra: E)
INSERT INTO regra_condicao (id, regra_id, tipo, fator, grupo_fator, medicao, agregacao, n_leituras, janela_horas, evento, direcao, unidade, operador, v1, v2, negar) VALUES
    (33, 30, 'SEMPRE',           NULL,                       NULL,                  NULL,           NULL,     NULL, NULL, NULL,         NULL,    NULL,  NULL, NULL, NULL, false),
    (34, 31, 'FATOR',            'USO_INSULINA',             NULL,                  NULL,           NULL,     NULL, NULL, NULL,         NULL,    NULL,  NULL, NULL, NULL, false),
    (35, 32, 'FATOR',            NULL,                       'DESCOMPENSACAO_DM',   NULL,           NULL,     NULL, NULL, NULL,         NULL,    NULL,  NULL, NULL, NULL, false),
    (36, 33, 'VARIACAO_MEDICAO', NULL,                       NULL,                  'PESO',         NULL,     NULL, 8760, NULL,         'QUEDA', 'PCT', '>=', 5,    NULL, false),
    (37, 34, 'MEDICAO',          NULL,                       NULL,                  'HBA1C',        'ULTIMA', NULL, 8760, NULL,         NULL,    NULL,  '>',  7,    NULL, false),
    (38, 34, 'MEDICAO',          NULL,                       NULL,                  'HBA1C',        'ULTIMA', NULL, 8760, NULL,         NULL,    NULL,  '<=', 9,    NULL, false),
    (39, 35, 'FATOR',            NULL,                       'LOA_DM',              NULL,           NULL,     NULL, NULL, NULL,         NULL,    NULL,  NULL, NULL, NULL, false),
    (40, 36, 'MEDICAO',          NULL,                       NULL,                  'HBA1C',        'ULTIMA', NULL, 8760, NULL,         NULL,    NULL,  '>',  9,    NULL, false),
    (41, 37, 'MEDICAO',          NULL,                       NULL,                  'GLIC_CAPILAR', 'PIOR',   NULL, 72,   NULL,         NULL,    NULL,  '>',  300,  NULL, false),
    (42, 37, 'FATOR',            NULL,                       'SINTOMAS_AGUDOS_DM',  NULL,           NULL,     NULL, NULL, NULL,         NULL,    NULL,  NULL, NULL, NULL, false),
    (43, 38, 'MEDICAO',          NULL,                       NULL,                  'GLIC_CAPILAR', 'PIOR',   NULL, 72,   NULL,         NULL,    NULL,  '<',  54,   NULL, false),
    (44, 39, 'FATOR',            NULL,                       'FATOR_RISCO_CRONICO', NULL,           NULL,     NULL, NULL, NULL,         NULL,    NULL,  NULL, NULL, NULL, false),
    (45, 40, 'FATOR',            NULL,                       'LISTA_B_DM',          NULL,           NULL,     NULL, NULL, NULL,         NULL,    NULL,  NULL, NULL, NULL, false),
    (46, 41, 'CONTAGEM_FATORES', NULL,                       'FATOR_RISCO_CRONICO', NULL,           NULL,     NULL, NULL, NULL,         NULL,    NULL,  '>=', 2,    NULL, false),
    (47, 42, 'EVENTO',           NULL,                       NULL,                  NULL,           NULL,     NULL, 4320, 'URGENCIA',   NULL,    NULL,  '>=', 2,    NULL, false),
    (48, 43, 'EVENTO',           NULL,                       NULL,                  NULL,           NULL,     NULL, 4320, 'INTERNACAO', NULL,    NULL,  '>=', 1,    NULL, false),
    (49, 44, 'FATOR',            NULL,                       'BARREIRA_MODERADA',   NULL,           NULL,     NULL, NULL, NULL,         NULL,    NULL,  NULL, NULL, NULL, false),
    (50, 45, 'FATOR',            NULL,                       'BARREIRA_GRAVE',      NULL,           NULL,     NULL, NULL, NULL,         NULL,    NULL,  NULL, NULL, NULL, false),
    (51, 46, 'ADESAO',           NULL,                       NULL,                  NULL,           NULL,     NULL, NULL, NULL,         NULL,    NULL,  '>=', 50,   NULL, false),
    (52, 46, 'ADESAO',           NULL,                       NULL,                  NULL,           NULL,     NULL, NULL, NULL,         NULL,    NULL,  '<',  80,   NULL, false),
    (53, 47, 'ADESAO',           NULL,                       NULL,                  NULL,           NULL,     NULL, NULL, NULL,         NULL,    NULL,  '<',  50,   NULL, false),
    (54, 48, 'FATOR',            'AUTOCUIDADO_COMPROMETIDO', NULL,                  NULL,           NULL,     NULL, NULL, NULL,         NULL,    NULL,  NULL, NULL, NULL, false),
    (55, 49, 'IDADE',            NULL,                       NULL,                  NULL,           NULL,     NULL, NULL, NULL,         NULL,    NULL,  '>=', 60,   NULL, false),
    (56, 50, 'FATOR',            NULL,                       'PSICOLOGICO',         NULL,           NULL,     NULL, NULL, NULL,         NULL,    NULL,  NULL, NULL, NULL, false),
    (57, 51, 'MEDICAO',          NULL,                       NULL,                  'GLIC_JEJUM',   'ULTIMA', NULL, 72,   NULL,         NULL,    NULL,  '>',  200,  NULL, false),
    (58, 52, 'MEDICAO',          NULL,                       NULL,                  'GLIC_CAPILAR', 'PIOR',   NULL, 72,   NULL,         NULL,    NULL,  '>',  240,  NULL, false),
    (59, 52, 'IDADE',            NULL,                       NULL,                  NULL,           NULL,     NULL, NULL, NULL,         NULL,    NULL,  '>=', 18,   NULL, false),
    (60, 53, 'MEDICAO',          NULL,                       NULL,                  'GLIC_CAPILAR', 'PIOR',   NULL, 72,   NULL,         NULL,    NULL,  '>',  250,  NULL, false),
    (61, 53, 'IDADE',            NULL,                       NULL,                  NULL,           NULL,     NULL, NULL, NULL,         NULL,    NULL,  '<=', 17,   NULL, false),
    (62, 54, 'MEDICAO',          NULL,                       NULL,                  'GLIC_CAPILAR', 'PIOR',   NULL, 72,   NULL,         NULL,    NULL,  '<',  60,   NULL, false),
    (63, 55, 'FATOR',            NULL,                       'GESTACAO_ROTEAMENTO', NULL,           NULL,     NULL, NULL, NULL,         NULL,    NULL,  NULL, NULL, NULL, false);

-- =============================================================================
-- Matriz PNAR v2 (id 3) · capítulo 8.3
-- =============================================================================
-- A · Criticidade clínica (vale o nível mais grave)
INSERT INTO criterio (id, matriz_id, dimensao, grupo, nivel, pontos, descricao) VALUES
    (29, 3, 'A', 'A', 'Leve',     1, 'Edema discreto; náuseas sem desidratação; movimentos fetais normais'),
    (30, 3, 'A', 'A', 'Moderado', 2, 'PA 140–159/90–109; proteinúria 1+; DMG controlada com dieta; redução leve de MF; edema de MMII; cefaleia ocasional'),
    (31, 3, 'A', 'A', 'Grave',    4, 'Pré-eclâmpsia sem crise: proteinúria >= 2+, cefaleia intensa, distúrbios visuais, dor epigástrica, oligúria, redução acentuada de MF; DMG descompensada ou em fármaco'),
    (32, 3, 'A', 'A', 'Crítico',  6, 'PA >= 160/110; proteinúria 3+; SpO2 < 94%; MF ausentes; convulsão; oligúria < 500 mL/dia: navegação imediata à maternidade');

-- B · Vulnerabilidade clínica (vale o nível mais grave)
INSERT INTO criterio (id, matriz_id, dimensao, grupo, nivel, pontos, descricao) VALUES
    (33, 3, 'B', 'B', '1 doença crônica controlada',              1, 'Dislipidemia, tabagismo, alcoolismo, obesidade'),
    (34, 3, 'B', 'B', 'Mais de 1 doença crônica ou complicações', 3, 'Lista B da matriz PNAR ou 2+ fatores de risco crônicos'),
    (35, 3, 'B', 'B', 'Condição aguda recente',                   5, '2 consultas de urgência e/ou 1 internação nos últimos 6 meses');

-- C · Barreiras e fragilidade (vale o nível mais grave)
INSERT INTO criterio (id, matriz_id, dimensao, grupo, nivel, pontos, descricao) VALUES
    (36, 3, 'C', 'C', 'Barreiras moderadas', 2, 'Dificuldade de transporte, baixa escolaridade, risco alimentar'),
    (37, 3, 'C', 'C', 'Barreiras graves',    4, 'Isolamento social, extrema pobreza, analfabetismo, situação de rua, desemprego');

-- D · Risco comportamental / adesão, a partir do 2º contato (vale o nível mais grave)
INSERT INTO criterio (id, matriz_id, dimensao, grupo, nivel, pontos, descricao) VALUES
    (38, 3, 'D', 'D', 'Adesão parcial',              2, '50–79% das orientações cumpridas'),
    (39, 3, 'D', 'D', 'Falta de adesão ou abandono', 4, '< 50% das orientações cumpridas ou autocuidado comprometido (seção 13)');

-- E · Fatores customizáveis (um grupo por fator: os grupos se somam)
INSERT INTO criterio (id, matriz_id, dimensao, grupo, nivel, pontos, descricao) VALUES
    (40, 3, 'E', 'E_IDADE',       'Idade materna de risco', 2, 'Idade materna <= 19 ou >= 35 anos (CONFIRMAR pontos)'),
    (41, 3, 'E', 'E_PSICOLOGICO', 'Fatores psicológicos',   2, 'Ansiedade, depressão, transtornos mentais, limitação intelectual');

-- Regras da matriz PNAR (regras do mesmo critério/gatilho: OU)
INSERT INTO regra (id, criterio_id, gatilho_id, descricao) VALUES
    (56, 29, NULL, 'sempre (piso da dimensão)'),
    (57, 30, NULL, 'PAS última leitura (até 30 dias) >= 140'),
    (58, 30, NULL, 'PAD última leitura (até 30 dias) >= 90'),
    (59, 30, NULL, 'PROTEINURIA última leitura (até 30 dias) >= 1'),
    (60, 30, NULL, 'fator DMG'),
    (61, 30, NULL, 'algum fator do grupo MODERADO_PNAR'),
    (62, 31, NULL, 'fator PRE_ECLAMPSIA'),
    (63, 31, NULL, 'PROTEINURIA última leitura (até 30 dias) >= 2'),
    (64, 31, NULL, 'algum fator do grupo SINAIS_GRAVES_PNAR'),
    (65, 31, NULL, 'fator DMG E algum fator do grupo FARMACO_DM'),
    (66, 32, NULL, 'PAS pior leitura em 72 h >= 160'),
    (67, 32, NULL, 'PAD pior leitura em 72 h >= 110'),
    (68, 32, NULL, 'PROTEINURIA pior leitura em 72 h >= 3'),
    (69, 32, NULL, 'SPO2 pior leitura em 72 h < 94'),
    (70, 32, NULL, 'DIURESE_24H pior leitura em 72 h < 500'),
    (71, 32, NULL, 'algum fator do grupo CRITICO_PNAR'),
    (72, 33, NULL, 'algum fator do grupo FATOR_RISCO_CRONICO'),
    (73, 34, NULL, 'algum fator do grupo LISTA_B_PNAR'),
    (74, 34, NULL, 'nº de fatores do grupo FATOR_RISCO_CRONICO >= 2'),
    (75, 35, NULL, 'nº de URGENCIA em 180 dias >= 2'),
    (76, 35, NULL, 'nº de INTERNACAO em 180 dias >= 1'),
    (77, 36, NULL, 'algum fator do grupo BARREIRA_MODERADA'),
    (78, 37, NULL, 'algum fator do grupo BARREIRA_GRAVE'),
    (79, 38, NULL, 'adesão % >= 50 E adesão % < 80'),
    (80, 39, NULL, 'adesão % < 50'),
    (81, 39, NULL, 'fator AUTOCUIDADO_COMPROMETIDO'),
    (82, 40, NULL, 'idade <= 19'),
    (83, 40, NULL, 'idade >= 35'),
    (84, 41, NULL, 'algum fator do grupo PSICOLOGICO');

-- Condições das regras da matriz PNAR (condições da mesma regra: E)
INSERT INTO regra_condicao (id, regra_id, tipo, fator, grupo_fator, medicao, agregacao, n_leituras, janela_horas, evento, direcao, unidade, operador, v1, v2, negar) VALUES
    (64, 56, 'SEMPRE',           NULL,                       NULL,                  NULL,          NULL,     NULL, NULL, NULL,         NULL, NULL, NULL, NULL, NULL, false),
    (65, 57, 'MEDICAO',          NULL,                       NULL,                  'PAS',         'ULTIMA', NULL, 720,  NULL,         NULL, NULL, '>=', 140,  NULL, false),
    (66, 58, 'MEDICAO',          NULL,                       NULL,                  'PAD',         'ULTIMA', NULL, 720,  NULL,         NULL, NULL, '>=', 90,   NULL, false),
    (67, 59, 'MEDICAO',          NULL,                       NULL,                  'PROTEINURIA', 'ULTIMA', NULL, 720,  NULL,         NULL, NULL, '>=', 1,    NULL, false),
    (68, 60, 'FATOR',            'DMG',                      NULL,                  NULL,          NULL,     NULL, NULL, NULL,         NULL, NULL, NULL, NULL, NULL, false),
    (69, 61, 'FATOR',            NULL,                       'MODERADO_PNAR',       NULL,          NULL,     NULL, NULL, NULL,         NULL, NULL, NULL, NULL, NULL, false),
    (70, 62, 'FATOR',            'PRE_ECLAMPSIA',            NULL,                  NULL,          NULL,     NULL, NULL, NULL,         NULL, NULL, NULL, NULL, NULL, false),
    (71, 63, 'MEDICAO',          NULL,                       NULL,                  'PROTEINURIA', 'ULTIMA', NULL, 720,  NULL,         NULL, NULL, '>=', 2,    NULL, false),
    (72, 64, 'FATOR',            NULL,                       'SINAIS_GRAVES_PNAR',  NULL,          NULL,     NULL, NULL, NULL,         NULL, NULL, NULL, NULL, NULL, false),
    (73, 65, 'FATOR',            'DMG',                      NULL,                  NULL,          NULL,     NULL, NULL, NULL,         NULL, NULL, NULL, NULL, NULL, false),
    (74, 65, 'FATOR',            NULL,                       'FARMACO_DM',          NULL,          NULL,     NULL, NULL, NULL,         NULL, NULL, NULL, NULL, NULL, false),
    (75, 66, 'MEDICAO',          NULL,                       NULL,                  'PAS',         'PIOR',   NULL, 72,   NULL,         NULL, NULL, '>=', 160,  NULL, false),
    (76, 67, 'MEDICAO',          NULL,                       NULL,                  'PAD',         'PIOR',   NULL, 72,   NULL,         NULL, NULL, '>=', 110,  NULL, false),
    (77, 68, 'MEDICAO',          NULL,                       NULL,                  'PROTEINURIA', 'PIOR',   NULL, 72,   NULL,         NULL, NULL, '>=', 3,    NULL, false),
    (78, 69, 'MEDICAO',          NULL,                       NULL,                  'SPO2',        'PIOR',   NULL, 72,   NULL,         NULL, NULL, '<',  94,   NULL, false),
    (79, 70, 'MEDICAO',          NULL,                       NULL,                  'DIURESE_24H', 'PIOR',   NULL, 72,   NULL,         NULL, NULL, '<',  500,  NULL, false),
    (80, 71, 'FATOR',            NULL,                       'CRITICO_PNAR',        NULL,          NULL,     NULL, NULL, NULL,         NULL, NULL, NULL, NULL, NULL, false),
    (81, 72, 'FATOR',            NULL,                       'FATOR_RISCO_CRONICO', NULL,          NULL,     NULL, NULL, NULL,         NULL, NULL, NULL, NULL, NULL, false),
    (82, 73, 'FATOR',            NULL,                       'LISTA_B_PNAR',        NULL,          NULL,     NULL, NULL, NULL,         NULL, NULL, NULL, NULL, NULL, false),
    (83, 74, 'CONTAGEM_FATORES', NULL,                       'FATOR_RISCO_CRONICO', NULL,          NULL,     NULL, NULL, NULL,         NULL, NULL, '>=', 2,    NULL, false),
    (84, 75, 'EVENTO',           NULL,                       NULL,                  NULL,          NULL,     NULL, 4320, 'URGENCIA',   NULL, NULL, '>=', 2,    NULL, false),
    (85, 76, 'EVENTO',           NULL,                       NULL,                  NULL,          NULL,     NULL, 4320, 'INTERNACAO', NULL, NULL, '>=', 1,    NULL, false),
    (86, 77, 'FATOR',            NULL,                       'BARREIRA_MODERADA',   NULL,          NULL,     NULL, NULL, NULL,         NULL, NULL, NULL, NULL, NULL, false),
    (87, 78, 'FATOR',            NULL,                       'BARREIRA_GRAVE',      NULL,          NULL,     NULL, NULL, NULL,         NULL, NULL, NULL, NULL, NULL, false),
    (88, 79, 'ADESAO',           NULL,                       NULL,                  NULL,          NULL,     NULL, NULL, NULL,         NULL, NULL, '>=', 50,   NULL, false),
    (89, 79, 'ADESAO',           NULL,                       NULL,                  NULL,          NULL,     NULL, NULL, NULL,         NULL, NULL, '<',  80,   NULL, false),
    (90, 80, 'ADESAO',           NULL,                       NULL,                  NULL,          NULL,     NULL, NULL, NULL,         NULL, NULL, '<',  50,   NULL, false),
    (91, 81, 'FATOR',            'AUTOCUIDADO_COMPROMETIDO', NULL,                  NULL,          NULL,     NULL, NULL, NULL,         NULL, NULL, NULL, NULL, NULL, false),
    (92, 82, 'IDADE',            NULL,                       NULL,                  NULL,          NULL,     NULL, NULL, NULL,         NULL, NULL, '<=', 19,   NULL, false),
    (93, 83, 'IDADE',            NULL,                       NULL,                  NULL,          NULL,     NULL, NULL, NULL,         NULL, NULL, '>=', 35,   NULL, false),
    (94, 84, 'FATOR',            NULL,                       'PSICOLOGICO',         NULL,          NULL,     NULL, NULL, NULL,         NULL, NULL, NULL, NULL, NULL, false);

-- =============================================================================
-- Matriz TB v2 (id 4) · capítulo 8.4
-- =============================================================================
-- A · Criticidade clínica (vale o nível mais grave)
INSERT INTO criterio (id, matriz_id, dimensao, grupo, nivel, pontos, descricao) VALUES
    (42, 4, 'A', 'A', 'Leve',     1, 'Tosse ocasional (< 3 semanas); sem febre, emagrecimento ou sudorese noturna'),
    (43, 4, 'A', 'A', 'Moderado', 2, 'Tosse > 3 semanas; emagrecimento 5–10%; sudorese noturna ocasional; febre vespertina; fadiga'),
    (44, 4, 'A', 'A', 'Grave',    4, 'Hemoptise; dispneia moderada; emagrecimento > 10%; sudorese profusa; dor torácica; caquexia'),
    (45, 4, 'A', 'A', 'Crítico',  6, 'Dispneia em repouso; hemoptise abundante; SpO2 < 92%; febre alta persistente; alteração do estado mental');

-- B · Vulnerabilidade clínica (vale o nível mais grave)
INSERT INTO criterio (id, matriz_id, dimensao, grupo, nivel, pontos, descricao) VALUES
    (46, 4, 'B', 'B', '1 doença crônica controlada',              1, 'Dislipidemia, tabagismo, alcoolismo, obesidade'),
    (47, 4, 'B', 'B', 'Mais de 1 doença crônica ou complicações', 3, 'Lista B da matriz TB ou 2+ fatores de risco crônicos'),
    (48, 4, 'B', 'B', 'Condição aguda recente',                   5, '2 consultas de urgência e/ou 1 internação nos últimos 6 meses');

-- C · Barreiras e fragilidade (vale o nível mais grave)
INSERT INTO criterio (id, matriz_id, dimensao, grupo, nivel, pontos, descricao) VALUES
    (49, 4, 'C', 'C', 'Barreiras moderadas', 2, 'Dificuldade de transporte, baixa escolaridade, risco alimentar'),
    (50, 4, 'C', 'C', 'Barreiras graves',    4, 'Isolamento social, extrema pobreza, analfabetismo, situação de rua, desemprego');

-- D · Risco comportamental / adesão, a partir do 2º contato (vale o nível mais grave)
INSERT INTO criterio (id, matriz_id, dimensao, grupo, nivel, pontos, descricao) VALUES
    (51, 4, 'D', 'D', 'Adesão parcial',              2, '50–79% das orientações cumpridas'),
    (52, 4, 'D', 'D', 'Falta de adesão ou abandono', 4, '< 50% das orientações cumpridas ou autocuidado comprometido (seção 13)');

-- E · Fatores customizáveis (um grupo por fator: os grupos se somam)
INSERT INTO criterio (id, matriz_id, dimensao, grupo, nivel, pontos, descricao) VALUES
    (53, 4, 'E', 'E_GESTACAO_HIV', 'Gestação e/ou HIV',       4, 'Gestação e/ou HIV (B20–B24)'),
    (54, 4, 'E', 'E_IDADE',        'Idade < 5 ou >= 60 anos', 2, 'Idade < 5 ou >= 60 anos'),
    (55, 4, 'E', 'E_PSICOLOGICO',  'Fatores psicológicos',    2, 'Ansiedade, depressão, transtornos mentais, limitação intelectual');

-- Gatilhos (sem pontos)
INSERT INTO gatilho (id, matriz_id, codigo, descricao, efeito, prazo_horas, linha_destino) VALUES
    (6, 4, 'FALTOSO_TDO', 'Faltoso de TDO ou BAAR persistente no 2º/4º mês: prioridade alta automática', 'PRIORIDADE_ALTA', NULL, NULL);

-- Regras da matriz TB (regras do mesmo critério/gatilho: OU)
INSERT INTO regra (id, criterio_id, gatilho_id, descricao) VALUES
    (85,  42,   NULL, 'sempre (piso da dimensão)'),
    (86,  43,   NULL, 'algum fator do grupo MODERADO_TB'),
    (87,  43,   NULL, 'PESO queda% em 180 dias entre 5 e 10'),
    (88,  44,   NULL, 'algum fator do grupo GRAVE_TB'),
    (89,  44,   NULL, 'PESO queda% em 180 dias > 10'),
    (90,  45,   NULL, 'algum fator do grupo CRITICO_TB'),
    (91,  45,   NULL, 'SPO2 pior leitura em 72 h < 92'),
    (92,  46,   NULL, 'algum fator do grupo FATOR_RISCO_CRONICO'),
    (93,  47,   NULL, 'algum fator do grupo LISTA_B_TB'),
    (94,  47,   NULL, 'nº de fatores do grupo FATOR_RISCO_CRONICO >= 2'),
    (95,  48,   NULL, 'nº de URGENCIA em 180 dias >= 2'),
    (96,  48,   NULL, 'nº de INTERNACAO em 180 dias >= 1'),
    (97,  49,   NULL, 'algum fator do grupo BARREIRA_MODERADA'),
    (98,  50,   NULL, 'algum fator do grupo BARREIRA_GRAVE'),
    (99,  51,   NULL, 'adesão % >= 50 E adesão % < 80'),
    (100, 52,   NULL, 'adesão % < 50'),
    (101, 52,   NULL, 'fator AUTOCUIDADO_COMPROMETIDO'),
    (102, 53,   NULL, 'algum fator do grupo GESTACAO'),
    (103, 53,   NULL, 'algum fator do grupo HIV'),
    (104, 54,   NULL, 'idade < 5'),
    (105, 54,   NULL, 'idade >= 60'),
    (106, 55,   NULL, 'algum fator do grupo PSICOLOGICO'),
    (107, NULL, 6,    'fator FALTOSO_TDO'),
    (108, NULL, 6,    'fator BAAR_PERSISTENTE');

-- Condições das regras da matriz TB (condições da mesma regra: E)
INSERT INTO regra_condicao (id, regra_id, tipo, fator, grupo_fator, medicao, agregacao, n_leituras, janela_horas, evento, direcao, unidade, operador, v1, v2, negar) VALUES
    (95,  85,  'SEMPRE',           NULL,                       NULL,                  NULL,   NULL,   NULL, NULL, NULL,         NULL,    NULL,  NULL,    NULL, NULL, false),
    (96,  86,  'FATOR',            NULL,                       'MODERADO_TB',         NULL,   NULL,   NULL, NULL, NULL,         NULL,    NULL,  NULL,    NULL, NULL, false),
    (97,  87,  'VARIACAO_MEDICAO', NULL,                       NULL,                  'PESO', NULL,   NULL, 4320, NULL,         'QUEDA', 'PCT', 'ENTRE', 5,    10,   false),
    (98,  88,  'FATOR',            NULL,                       'GRAVE_TB',            NULL,   NULL,   NULL, NULL, NULL,         NULL,    NULL,  NULL,    NULL, NULL, false),
    (99,  89,  'VARIACAO_MEDICAO', NULL,                       NULL,                  'PESO', NULL,   NULL, 4320, NULL,         'QUEDA', 'PCT', '>',     10,   NULL, false),
    (100, 90,  'FATOR',            NULL,                       'CRITICO_TB',          NULL,   NULL,   NULL, NULL, NULL,         NULL,    NULL,  NULL,    NULL, NULL, false),
    (101, 91,  'MEDICAO',          NULL,                       NULL,                  'SPO2', 'PIOR', NULL, 72,   NULL,         NULL,    NULL,  '<',     92,   NULL, false),
    (102, 92,  'FATOR',            NULL,                       'FATOR_RISCO_CRONICO', NULL,   NULL,   NULL, NULL, NULL,         NULL,    NULL,  NULL,    NULL, NULL, false),
    (103, 93,  'FATOR',            NULL,                       'LISTA_B_TB',          NULL,   NULL,   NULL, NULL, NULL,         NULL,    NULL,  NULL,    NULL, NULL, false),
    (104, 94,  'CONTAGEM_FATORES', NULL,                       'FATOR_RISCO_CRONICO', NULL,   NULL,   NULL, NULL, NULL,         NULL,    NULL,  '>=',    2,    NULL, false),
    (105, 95,  'EVENTO',           NULL,                       NULL,                  NULL,   NULL,   NULL, 4320, 'URGENCIA',   NULL,    NULL,  '>=',    2,    NULL, false),
    (106, 96,  'EVENTO',           NULL,                       NULL,                  NULL,   NULL,   NULL, 4320, 'INTERNACAO', NULL,    NULL,  '>=',    1,    NULL, false),
    (107, 97,  'FATOR',            NULL,                       'BARREIRA_MODERADA',   NULL,   NULL,   NULL, NULL, NULL,         NULL,    NULL,  NULL,    NULL, NULL, false),
    (108, 98,  'FATOR',            NULL,                       'BARREIRA_GRAVE',      NULL,   NULL,   NULL, NULL, NULL,         NULL,    NULL,  NULL,    NULL, NULL, false),
    (109, 99,  'ADESAO',           NULL,                       NULL,                  NULL,   NULL,   NULL, NULL, NULL,         NULL,    NULL,  '>=',    50,   NULL, false),
    (110, 99,  'ADESAO',           NULL,                       NULL,                  NULL,   NULL,   NULL, NULL, NULL,         NULL,    NULL,  '<',     80,   NULL, false),
    (111, 100, 'ADESAO',           NULL,                       NULL,                  NULL,   NULL,   NULL, NULL, NULL,         NULL,    NULL,  '<',     50,   NULL, false),
    (112, 101, 'FATOR',            'AUTOCUIDADO_COMPROMETIDO', NULL,                  NULL,   NULL,   NULL, NULL, NULL,         NULL,    NULL,  NULL,    NULL, NULL, false),
    (113, 102, 'FATOR',            NULL,                       'GESTACAO',            NULL,   NULL,   NULL, NULL, NULL,         NULL,    NULL,  NULL,    NULL, NULL, false),
    (114, 103, 'FATOR',            NULL,                       'HIV',                 NULL,   NULL,   NULL, NULL, NULL,         NULL,    NULL,  NULL,    NULL, NULL, false),
    (115, 104, 'IDADE',            NULL,                       NULL,                  NULL,   NULL,   NULL, NULL, NULL,         NULL,    NULL,  '<',     5,    NULL, false),
    (116, 105, 'IDADE',            NULL,                       NULL,                  NULL,   NULL,   NULL, NULL, NULL,         NULL,    NULL,  '>=',    60,   NULL, false),
    (117, 106, 'FATOR',            NULL,                       'PSICOLOGICO',         NULL,   NULL,   NULL, NULL, NULL,         NULL,    NULL,  NULL,    NULL, NULL, false),
    (118, 107, 'FATOR',            'FALTOSO_TDO',              NULL,                  NULL,   NULL,   NULL, NULL, NULL,         NULL,    NULL,  NULL,    NULL, NULL, false),
    (119, 108, 'FATOR',            'BAAR_PERSISTENTE',         NULL,                  NULL,   NULL,   NULL, NULL, NULL,         NULL,    NULL,  NULL,    NULL, NULL, false);

-- =============================================================================
-- Matriz COVID v2 (id 5) · capítulo 8.5
-- =============================================================================
-- A · Criticidade clínica (vale o nível mais grave)
INSERT INTO criterio (id, matriz_id, dimensao, grupo, nivel, pontos, descricao) VALUES
    (56, 5, 'A', 'A', 'Leve',     1, 'Tosse, coriza, dor de garganta, febre < 38,5 °C ou ausente, mialgia, fadiga, anosmia, ageusia'),
    (57, 5, 'A', 'A', 'Moderado', 2, 'Febre >= 38,5 °C por > 2 dias; tosse persistente; dispneia leve/ao esforço; prostração'),
    (58, 5, 'A', 'A', 'Grave',    4, 'Dispneia em repouso ou ao mínimo esforço; dor torácica persistente; SpO2 <= 94%; cianose'),
    (59, 5, 'A', 'A', 'Crítico',  6, 'SpO2 < 92% (ou queda > 3% na marcha); FR > 30; PAS < 90; alteração do estado mental');

-- B · Vulnerabilidade clínica (vale o nível mais grave)
INSERT INTO criterio (id, matriz_id, dimensao, grupo, nivel, pontos, descricao) VALUES
    (60, 5, 'B', 'B', '1 doença crônica controlada',              1, 'Dislipidemia, tabagismo, alcoolismo, obesidade'),
    (61, 5, 'B', 'B', 'Mais de 1 doença crônica ou complicações', 3, 'Lista B da matriz COVID ou 2+ fatores de risco crônicos'),
    (62, 5, 'B', 'B', 'Condição aguda recente',                   5, '2 consultas de urgência e/ou 1 internação nos últimos 6 meses');

-- C · Barreiras e fragilidade (vale o nível mais grave)
INSERT INTO criterio (id, matriz_id, dimensao, grupo, nivel, pontos, descricao) VALUES
    (63, 5, 'C', 'C', 'Barreiras moderadas', 2, 'Dificuldade de transporte, baixa escolaridade, risco alimentar'),
    (64, 5, 'C', 'C', 'Barreiras graves',    4, 'Isolamento social, extrema pobreza, analfabetismo, situação de rua, desemprego');

-- D · Risco comportamental / adesão, a partir do 2º contato (vale o nível mais grave)
INSERT INTO criterio (id, matriz_id, dimensao, grupo, nivel, pontos, descricao) VALUES
    (65, 5, 'D', 'D', 'Adesão parcial',              2, '50–79% das orientações cumpridas'),
    (66, 5, 'D', 'D', 'Falta de adesão ou abandono', 4, '< 50% das orientações cumpridas ou autocuidado comprometido (seção 13)');

-- E · Fatores customizáveis (um grupo por fator: os grupos se somam)
INSERT INTO criterio (id, matriz_id, dimensao, grupo, nivel, pontos, descricao) VALUES
    (67, 5, 'E', 'E_GESTACAO',    'Gestação / puerpério', 4, 'Gestante ou puérpera'),
    (68, 5, 'E', 'E_IDADE',       'Idade >= 60 anos',     2, 'Idade >= 60 anos'),
    (69, 5, 'E', 'E_PSICOLOGICO', 'Fatores psicológicos', 2, 'Ansiedade, depressão, transtornos mentais, limitação intelectual');

-- Gatilhos (sem pontos)
INSERT INTO gatilho (id, matriz_id, codigo, descricao, efeito, prazo_horas, linha_destino) VALUES
    (7, 5, 'COVID_NAVEGACAO_PRESENCIAL', 'Quadro grave de COVID-19: navegação presencial', 'ALERTA_24H', 24, NULL);

-- Regras da matriz COVID (regras do mesmo critério/gatilho: OU)
INSERT INTO regra (id, criterio_id, gatilho_id, descricao) VALUES
    (109, 56,   NULL, 'sempre (piso da dimensão)'),
    (110, 57,   NULL, 'algum fator do grupo MODERADO_COVID'),
    (111, 58,   NULL, 'algum fator do grupo GRAVE_COVID'),
    (112, 58,   NULL, 'SPO2 pior leitura em 72 h <= 94'),
    (113, 59,   NULL, 'SPO2 pior leitura em 72 h < 92'),
    (114, 59,   NULL, 'FR pior leitura em 72 h > 30'),
    (115, 59,   NULL, 'PAS pior leitura em 72 h < 90'),
    (116, 59,   NULL, 'algum fator do grupo CRITICO_COVID'),
    (117, 60,   NULL, 'algum fator do grupo FATOR_RISCO_CRONICO'),
    (118, 61,   NULL, 'algum fator do grupo LISTA_B_COVID'),
    (119, 61,   NULL, 'nº de fatores do grupo FATOR_RISCO_CRONICO >= 2'),
    (120, 62,   NULL, 'nº de URGENCIA em 180 dias >= 2'),
    (121, 62,   NULL, 'nº de INTERNACAO em 180 dias >= 1'),
    (122, 63,   NULL, 'algum fator do grupo BARREIRA_MODERADA'),
    (123, 64,   NULL, 'algum fator do grupo BARREIRA_GRAVE'),
    (124, 65,   NULL, 'adesão % >= 50 E adesão % < 80'),
    (125, 66,   NULL, 'adesão % < 50'),
    (126, 66,   NULL, 'fator AUTOCUIDADO_COMPROMETIDO'),
    (127, 67,   NULL, 'algum fator do grupo GESTACAO'),
    (128, 68,   NULL, 'idade >= 60'),
    (129, 69,   NULL, 'algum fator do grupo PSICOLOGICO'),
    (130, NULL, 7,    'algum fator do grupo GRAVE_COVID'),
    (131, NULL, 7,    'SPO2 pior leitura em 72 h <= 94');

-- Condições das regras da matriz COVID (condições da mesma regra: E)
INSERT INTO regra_condicao (id, regra_id, tipo, fator, grupo_fator, medicao, agregacao, n_leituras, janela_horas, evento, direcao, unidade, operador, v1, v2, negar) VALUES
    (120, 109, 'SEMPRE',           NULL,                       NULL,                  NULL,   NULL,   NULL, NULL, NULL,         NULL, NULL, NULL, NULL, NULL, false),
    (121, 110, 'FATOR',            NULL,                       'MODERADO_COVID',      NULL,   NULL,   NULL, NULL, NULL,         NULL, NULL, NULL, NULL, NULL, false),
    (122, 111, 'FATOR',            NULL,                       'GRAVE_COVID',         NULL,   NULL,   NULL, NULL, NULL,         NULL, NULL, NULL, NULL, NULL, false),
    (123, 112, 'MEDICAO',          NULL,                       NULL,                  'SPO2', 'PIOR', NULL, 72,   NULL,         NULL, NULL, '<=', 94,   NULL, false),
    (124, 113, 'MEDICAO',          NULL,                       NULL,                  'SPO2', 'PIOR', NULL, 72,   NULL,         NULL, NULL, '<',  92,   NULL, false),
    (125, 114, 'MEDICAO',          NULL,                       NULL,                  'FR',   'PIOR', NULL, 72,   NULL,         NULL, NULL, '>',  30,   NULL, false),
    (126, 115, 'MEDICAO',          NULL,                       NULL,                  'PAS',  'PIOR', NULL, 72,   NULL,         NULL, NULL, '<',  90,   NULL, false),
    (127, 116, 'FATOR',            NULL,                       'CRITICO_COVID',       NULL,   NULL,   NULL, NULL, NULL,         NULL, NULL, NULL, NULL, NULL, false),
    (128, 117, 'FATOR',            NULL,                       'FATOR_RISCO_CRONICO', NULL,   NULL,   NULL, NULL, NULL,         NULL, NULL, NULL, NULL, NULL, false),
    (129, 118, 'FATOR',            NULL,                       'LISTA_B_COVID',       NULL,   NULL,   NULL, NULL, NULL,         NULL, NULL, NULL, NULL, NULL, false),
    (130, 119, 'CONTAGEM_FATORES', NULL,                       'FATOR_RISCO_CRONICO', NULL,   NULL,   NULL, NULL, NULL,         NULL, NULL, '>=', 2,    NULL, false),
    (131, 120, 'EVENTO',           NULL,                       NULL,                  NULL,   NULL,   NULL, 4320, 'URGENCIA',   NULL, NULL, '>=', 2,    NULL, false),
    (132, 121, 'EVENTO',           NULL,                       NULL,                  NULL,   NULL,   NULL, 4320, 'INTERNACAO', NULL, NULL, '>=', 1,    NULL, false),
    (133, 122, 'FATOR',            NULL,                       'BARREIRA_MODERADA',   NULL,   NULL,   NULL, NULL, NULL,         NULL, NULL, NULL, NULL, NULL, false),
    (134, 123, 'FATOR',            NULL,                       'BARREIRA_GRAVE',      NULL,   NULL,   NULL, NULL, NULL,         NULL, NULL, NULL, NULL, NULL, false),
    (135, 124, 'ADESAO',           NULL,                       NULL,                  NULL,   NULL,   NULL, NULL, NULL,         NULL, NULL, '>=', 50,   NULL, false),
    (136, 124, 'ADESAO',           NULL,                       NULL,                  NULL,   NULL,   NULL, NULL, NULL,         NULL, NULL, '<',  80,   NULL, false),
    (137, 125, 'ADESAO',           NULL,                       NULL,                  NULL,   NULL,   NULL, NULL, NULL,         NULL, NULL, '<',  50,   NULL, false),
    (138, 126, 'FATOR',            'AUTOCUIDADO_COMPROMETIDO', NULL,                  NULL,   NULL,   NULL, NULL, NULL,         NULL, NULL, NULL, NULL, NULL, false),
    (139, 127, 'FATOR',            NULL,                       'GESTACAO',            NULL,   NULL,   NULL, NULL, NULL,         NULL, NULL, NULL, NULL, NULL, false),
    (140, 128, 'IDADE',            NULL,                       NULL,                  NULL,   NULL,   NULL, NULL, NULL,         NULL, NULL, '>=', 60,   NULL, false),
    (141, 129, 'FATOR',            NULL,                       'PSICOLOGICO',         NULL,   NULL,   NULL, NULL, NULL,         NULL, NULL, NULL, NULL, NULL, false),
    (142, 130, 'FATOR',            NULL,                       'GRAVE_COVID',         NULL,   NULL,   NULL, NULL, NULL,         NULL, NULL, NULL, NULL, NULL, false),
    (143, 131, 'MEDICAO',          NULL,                       NULL,                  'SPO2', 'PIOR', NULL, 72,   NULL,         NULL, NULL, '<=', 94,   NULL, false);

-- Sequências seguem a partir dos ids fixos
SELECT setval(pg_get_serial_sequence('telemon.matriz', 'id'), (SELECT max(id) FROM telemon.matriz));
SELECT setval(pg_get_serial_sequence('telemon.criterio', 'id'), (SELECT max(id) FROM telemon.criterio));
SELECT setval(pg_get_serial_sequence('telemon.gatilho', 'id'), (SELECT max(id) FROM telemon.gatilho));
SELECT setval(pg_get_serial_sequence('telemon.regra', 'id'), (SELECT max(id) FROM telemon.regra));
SELECT setval(pg_get_serial_sequence('telemon.regra_condicao', 'id'), (SELECT max(id) FROM telemon.regra_condicao));

COMMIT;
