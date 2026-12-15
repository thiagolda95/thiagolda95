-- =============================================================================
-- Motor de priorização do Telemonitoramento na APS
-- 04 · Carga do catálogo: parâmetros, faixas, fatores e as cinco matrizes
--      (HAS, DM, PNAR, TB, COVID-19), conforme o protocolo de 13/11/2026.
--
-- ATENÇÃO: as listas completas de definidores estão nas planilhas do Anexo A
-- (MATRIZ ... v2 corrigida). Aqui estão os definidores citados no texto do
-- protocolo. Itens marcados com "CONFIRMAR" precisam de validação clínica.
-- =============================================================================

SET search_path = telemon, public;

-- -----------------------------------------------------------------------------
-- Parâmetros
-- -----------------------------------------------------------------------------
INSERT INTO parametro (chave, valor, descricao) VALUES
('PONTOS_ALERTA_VITAL',            6,  'Pontos de criticidade que configuram alerta/gravidade (item 6.3)'),
('PRAZO_ALERTA_VITAL_HORAS',      24,  'Prazo de contato para alerta vital (item 6.3)'),
('PRAZO_ESCORE_ALTO_HORAS',       72,  'Prazo de contato para escore > 10 sem alerta vital (item 6.3)'),
('TENTATIVAS_PERDA_SEGUIMENTO',    3,  'Tentativas sem sucesso que caracterizam perda de seguimento (11.2)'),
('PRAZO_PERDA_SEGUIMENTO_HORAS',  72,  'Prazo para a supervisão decidir busca ativa / encerramento (CONFIRMAR)'),
('RETENTATIVA_HORAS',             24,  'Intervalo para nova tentativa após contato sem sucesso (CONFIRMAR)'),
('QUESTIONARIOS_POR_MES_PADRAO',   2,  'Automonitoramento: questionários por mês se nada for pactuado (4, 2 ou 1)'),
('INTERVALO_SEM_MATRIZ_DIAS',      7,  'Cadência de linhas sem matriz (sífilis, hanseníase, HPV) se nada for pactuado'),
('FILA_PCT_NOVOS',                30,  'Fila do operador: % novos encaminhamentos (6.6)'),
('FILA_PCT_ACOMPANHAMENTO',       30,  'Fila do operador: % acompanhamentos / contato subsequente (6.6)'),
('FILA_PCT_REAVALIACAO',          25,  'Fila do operador: % reavaliações de automonitoramento (6.6)'),
('FILA_PCT_TENTATIVAS',           10,  'Fila do operador: % tentativas após contato sem sucesso (6.6)'),
('FILA_PCT_RECLASSIFICADOS',       5,  'Fila do operador: % mínimo de reclassificados (6.6; recebe o arredondamento)');

-- Faixas de prioridade (item 6.3) e cadência padrão (6.5)
INSERT INTO faixa_prioridade VALUES
('BAIXA',    1,  0,    5, 'ASSINCRONO', 15, 90,   'Automonitoramento após 1º contato síncrono; reavaliação síncrona trimestral'),
('MODERADA', 2,  6,   10, 'SINCRONO',   15, NULL, 'Telemonitoramento síncrono semanal, quinzenal ou mensal'),
('ALTA',     3, 11, NULL, 'SINCRONO',    7, NULL, 'Contato síncrono prioritário em até 72 h; depois semanal ou quinzenal');

INSERT INTO linha_cuidado (codigo, nome, possui_matriz) VALUES
('HAS',         'Hipertensão arterial sistêmica',       true),
('DM',          'Diabetes mellitus',                    true),
('PNAR',        'Gestação de alto risco',               true),
('TB',          'Tuberculose',                          true),
('COVID',       'COVID-19',                             true),
('SIFILIS_GEST','Sífilis na gestação (sem matriz)',     false),
('HANSENIASE',  'Hanseníase (sem matriz, QSH)',         false),
('HPV',         'Resgate vacinal HPV (sem matriz)',     false);

INSERT INTO matriz (linha_cuidado, versao, vigente_desde, observacao)
SELECT codigo, 'v2', DATE '2026-11-13', 'MATRIZ ' || codigo || ' – v2 corrigida (13/11/2026)'
  FROM linha_cuidado WHERE possui_matriz;

INSERT INTO tipo_medicao VALUES
('PAS',          'Pressão arterial sistólica',   'mmHg',   40,  300),
('PAD',          'Pressão arterial diastólica',  'mmHg',   20,  200),
('GLIC_CAPILAR', 'Glicemia capilar',             'mg/dL',  10,  800),
('GLIC_JEJUM',   'Glicemia de jejum',            'mg/dL',  10,  800),
('HBA1C',        'Hemoglobina glicada',          '%',       3,   20),
('SPO2',         'Saturação de O2',              '%',      50,  100),
('FR',           'Frequência respiratória',      'irpm',    4,   80),
('FC',           'Frequência cardíaca',          'bpm',    20,  250),
('TEMP',         'Temperatura axilar',           '°C',     30,   45),
('PESO',         'Peso',                         'kg',    0.5,  400),
('PROTEINURIA',  'Proteinúria (fita)',           'cruzes',  0,    4),
('DIURESE_24H',  'Diurese em 24 h',              'mL',      0, 6000);

INSERT INTO tipo_evento VALUES
('URGENCIA',   'Atendimento em urgência/emergência (RUE)'),
('INTERNACAO', 'Internação hospitalar');

-- -----------------------------------------------------------------------------
-- Fatores
-- cfg_fator(código, nome, tipo, validade_dias, grupos[], CID-10[], CIAP-2[], fonte)
-- Sintomas valem 15 dias se não forem encerrados antes (CONFIRMAR).
-- -----------------------------------------------------------------------------

-- Fatores de risco / doenças crônicas de 1 ponto (dimensão B genérica)
SELECT cfg_fator('DISLIPIDEMIA', 'Dislipidemia',            'CONDICAO', NULL, '{FATOR_RISCO_CRONICO}', '{E78}', '{T93}', 'PEC');
SELECT cfg_fator('TABAGISMO',    'Tabagismo',               'CONDICAO', NULL, '{FATOR_RISCO_CRONICO}', '{F17,Z720}', '{P17}', 'PEC');
SELECT cfg_fator('ALCOOLISMO',   'Alcoolismo',              'CONDICAO', NULL, '{FATOR_RISCO_CRONICO,LISTA_B_HAS}', '{F10}', '{P15,P16}', 'PEC');
SELECT cfg_fator('OBESIDADE',    'Obesidade',               'CONDICAO', NULL, '{FATOR_RISCO_CRONICO,LISTA_B_COVID}', '{E66}', '{T82}', 'PEC');

-- Comorbidades / complicações (listas B)
SELECT cfg_fator('HAS',          'Hipertensão arterial',    'CONDICAO', NULL, '{LISTA_B_DM}', '{I10,I11,I12,I13,I15}', '{K86,K87}', 'PEC');
SELECT cfg_fator('DM',           'Diabetes mellitus',       'CONDICAO', NULL, '{LISTA_B_HAS,LISTA_B_PNAR,LISTA_B_TB,LISTA_B_COVID}', '{E10,E11,E12,E13,E14}', '{T89,T90}', 'PEC');
SELECT cfg_fator('DCV',          'Doença cardiovascular / cardiopatia', 'CONDICAO', NULL, '{LISTA_B_HAS,LISTA_B_DM,LISTA_B_PNAR,LISTA_B_TB,LISTA_B_COVID}', '{I20,I21,I22,I23,I24,I25,I50}', '{K74,K75,K76,K77}', 'PEC');
SELECT cfg_fator('DOENCA_CEREBROVASCULAR', 'Doença cerebrovascular', 'CONDICAO', NULL, '{LISTA_B_HAS,LISTA_B_DM}', '{I60,I61,I62,I63,I64,I69}', '{K90,K91}', 'PEC');
SELECT cfg_fator('AIT',          'Ataque isquêmico transitório', 'CONDICAO', NULL, '{LISTA_B_HAS,LISTA_B_DM}', '{G45}', '{K89}', 'PEC');
SELECT cfg_fator('DAP',          'Doença arterial periférica', 'CONDICAO', NULL, '{LISTA_B_HAS,LISTA_B_DM}', '{I70,I73}', '{K92}', 'PEC');
SELECT cfg_fator('DRC',          'Doença renal crônica',    'CONDICAO', NULL, '{LISTA_B_HAS,LISTA_B_DM,LISTA_B_PNAR,LISTA_B_TB,LISTA_B_COVID}', '{N18}', '{U99}', 'PEC');
SELECT cfg_fator('RETINOPATIA',  'Retinopatia',             'COMPLICACAO', NULL, '{LISTA_B_HAS,LOA_DM}', '{H350,H360,E103,E113,E143}', '{F83}', 'PEC');
SELECT cfg_fator('REVASCULARIZACAO', 'Revascularização prévia', 'CONDICAO', NULL, '{LISTA_B_HAS}', '{Z951,Z955}', '{}', 'PEC');
SELECT cfg_fator('HVE',          'Hipertrofia ventricular esquerda (LOA)', 'COMPLICACAO', NULL, '{LISTA_B_HAS}', '{I517}', '{}', 'PEC');
SELECT cfg_fator('NEFROPATIA_DIABETICA', 'Nefropatia diabética', 'COMPLICACAO', NULL, '{LOA_DM}', '{E102,E112,E142,N083}', '{}', 'PEC');
SELECT cfg_fator('NEUROPATIA_DIABETICA', 'Neuropatia diabética', 'COMPLICACAO', NULL, '{LOA_DM}', '{E104,E114,E144,G632}', '{}', 'PEC');
SELECT cfg_fator('PE_DIABETICO', 'Pé diabético',            'COMPLICACAO', NULL, '{LOA_DM}', '{E105,E115,E145}', '{}', 'PEC / SIT 10.5');
SELECT cfg_fator('AMPUTACAO',    'Amputação de membro inferior', 'COMPLICACAO', NULL, '{LOA_DM}', '{Z894,Z895,Z896,Z897}', '{}', 'PEC');
SELECT cfg_fator('DOENCA_RESPIRATORIA_CRONICA', 'Doença respiratória crônica', 'CONDICAO', NULL, '{LISTA_B_COVID}', '{J44,J45,J47,J84}', '{R95,R96}', 'PEC');
SELECT cfg_fator('IMUNOSSUPRESSAO', 'Imunossupressão',      'CONDICAO', NULL, '{LISTA_B_COVID}', '{D80,D81,D82,D83,D84}', '{}', 'PEC');
SELECT cfg_fator('DOENCA_CROMOSSOMICA', 'Doença cromossômica', 'CONDICAO', NULL, '{LISTA_B_COVID}', '{Q90,Q91,Q92,Q93,Q96,Q97,Q98,Q99}', '{}', 'PEC');
SELECT cfg_fator('HIV',          'HIV',                     'CONDICAO', NULL, '{HIV,LISTA_B_PNAR}', '{B20,B21,B22,B23,B24,Z21}', '{B90}', 'PEC / SINAN');
SELECT cfg_fator('HISTORICO_OBSTETRICO', 'Histórico obstétrico de risco', 'CONDICAO', NULL, '{LISTA_B_PNAR}', '{Z35,N96}', '{}', 'PEC');

-- Gestação
SELECT cfg_fator('GESTANTE',     'Gestante',                'GESTACAO', NULL, '{GESTACAO}', '{Z321,Z33,Z34,Z35}', '{W78,W84}', 'PEC');
SELECT cfg_fator('PUERPERA',     'Puérpera (até 42 dias)',  'GESTACAO', 42,   '{GESTACAO}', '{}', '{}', 'SIT');
SELECT cfg_fator('HAS_CRONICA_GESTACAO', 'HAS crônica na gestação', 'GESTACAO', NULL, '{GESTACAO,GESTACAO_ROTEAMENTO}', '{O10,O11}', '{}', 'PEC');
SELECT cfg_fator('DMG',          'Diabetes mellitus gestacional', 'GESTACAO', NULL, '{GESTACAO,GESTACAO_ROTEAMENTO}', '{O24}', '{W85}', 'PEC');
SELECT cfg_fator('PRE_ECLAMPSIA','Pré-eclâmpsia',           'GESTACAO', NULL, '{GESTACAO,GESTACAO_ROTEAMENTO}', '{O14}', '{W81}', 'PEC');
SELECT cfg_fator('ECLAMPSIA',    'Eclâmpsia / convulsão',   'GESTACAO', NULL, '{GESTACAO,GESTACAO_ROTEAMENTO,CRITICO_PNAR}', '{O15}', '{}', 'PEC');
SELECT cfg_fator('DMG_DESCOMPENSADA', 'DMG descompensada',  'GESTACAO', NULL, '{SINAIS_GRAVES_PNAR}', '{}', '{}', 'SIT 10.6');

-- Tratamentos e processo de cuidado
SELECT cfg_fator('USO_INSULINA', 'Uso de insulina',         'TRATAMENTO', NULL, '{FARMACO_DM}', '{}', '{}', 'PEC prescrição / SIT');
SELECT cfg_fator('USO_ANTIDIABETICO_ORAL', 'Uso de antidiabético oral', 'TRATAMENTO', NULL, '{FARMACO_DM}', '{}', '{}', 'PEC prescrição / SIT');
SELECT cfg_fator('FALTOSO_TDO',  'Faltoso de TDO',          'PROCESSO', 30, '{}', '{}', '{}', 'SIT / CICLOM');
SELECT cfg_fator('BAAR_PERSISTENTE', 'BAAR positivo no 2º/4º mês', 'PROCESSO', NULL, '{}', '{}', '{}', 'GAL');
SELECT cfg_fator('AUTOCUIDADO_COMPROMETIDO', 'Autocuidado comprometido (seção 13)', 'COMPORTAMENTAL', 90, '{}', '{}', '{}', 'SIT seção 13');
SELECT cfg_fator('RCV_ALTO',       'Risco cardiovascular alto (HEARTS)',       'RISCO_CV', 365, '{}', '{}', '{}', 'PEC 5.6 HEARTS');
SELECT cfg_fator('RCV_MUITO_ALTO', 'Risco cardiovascular muito alto (HEARTS)', 'RISCO_CV', 365, '{}', '{}', '{}', 'PEC 5.6 HEARTS');

-- Fatores psicológicos (dimensão E)
SELECT cfg_fator('DEPRESSAO',    'Depressão',               'PSICOLOGICO', NULL, '{PSICOLOGICO}', '{F32,F33}', '{P76}', 'PEC / SIT');
SELECT cfg_fator('ANSIEDADE',    'Ansiedade',               'PSICOLOGICO', NULL, '{PSICOLOGICO}', '{F41}', '{P74}', 'PEC / SIT');
SELECT cfg_fator('TRANSTORNO_MENTAL', 'Transtorno mental',  'PSICOLOGICO', NULL, '{PSICOLOGICO}', '{F20,F21,F22,F23,F24,F25,F28,F29,F31}', '{P72,P73}', 'PEC');
SELECT cfg_fator('LIMITACAO_INTELECTUAL', 'Limitação intelectual', 'PSICOLOGICO', NULL, '{PSICOLOGICO}', '{F70,F71,F72,F73,F78,F79}', '{P85}', 'PEC');

-- Barreiras (dimensão C, SIT seção 8). Desempate do item 6.2: cada fator está
-- só no nível que ele define; risco alimentar fica em "moderada"; desemprego
-- e analfabetismo em "grave".
SELECT cfg_fator('DIFICULDADE_TRANSPORTE', 'Dificuldade de transporte', 'SOCIAL', NULL, '{BARREIRA_MODERADA}', '{}', '{}', 'SIT seção 8');
SELECT cfg_fator('BAIXA_ESCOLARIDADE',     'Baixa escolaridade',        'SOCIAL', NULL, '{BARREIRA_MODERADA}', '{}', '{}', 'SIT seção 8');
SELECT cfg_fator('RISCO_ALIMENTAR',        'Risco / insegurança alimentar', 'SOCIAL', NULL, '{BARREIRA_MODERADA}', '{}', '{}', 'SIT seção 8');
SELECT cfg_fator('BAIXA_RENDA',            'Baixa renda',               'SOCIAL', NULL, '{BARREIRA_MODERADA}', '{}', '{}', 'SIT seção 8 (CONFIRMAR nível)');
SELECT cfg_fator('MORADIA_PRECARIA',       'Moradia precária / sem saneamento', 'SOCIAL', NULL, '{BARREIRA_MODERADA}', '{}', '{}', 'SIT seção 8 (CONFIRMAR nível)');
SELECT cfg_fator('ISOLAMENTO_SOCIAL',      'Isolamento social / sem rede de apoio', 'SOCIAL', NULL, '{BARREIRA_GRAVE}', '{}', '{}', 'SIT seção 8');
SELECT cfg_fator('EXTREMA_POBREZA',        'Extrema pobreza',           'SOCIAL', NULL, '{BARREIRA_GRAVE}', '{}', '{}', 'SIT seção 8');
SELECT cfg_fator('ANALFABETISMO',          'Analfabetismo',             'SOCIAL', NULL, '{BARREIRA_GRAVE}', '{}', '{}', 'SIT seção 8');
SELECT cfg_fator('SITUACAO_DE_RUA',        'Situação de rua',           'SOCIAL', NULL, '{BARREIRA_GRAVE}', '{}', '{}', 'SIT seção 8');
SELECT cfg_fator('DESEMPREGO',             'Desemprego / não trabalha', 'SOCIAL', NULL, '{BARREIRA_GRAVE}', '{}', '{}', 'SIT seção 8');

-- Sintomas e sinais (SIT seções 9–10). validade 15 dias.
-- HAS
SELECT cfg_fator('PALPITACOES',        'Palpitações',            'SINTOMA', 15, '{SINTOMAS_MODERADOS_HAS}');
SELECT cfg_fator('CEFALEIA_MODERADA',  'Cefaleia moderada',      'SINTOMA', 15, '{SINTOMAS_MODERADOS_HAS}');
SELECT cfg_fator('NUCALGIA_INTENSA',   'Nucalgia intensa',       'SINTOMA', 15, '{SINTOMAS_MODERADOS_HAS}');
SELECT cfg_fator('ANGINA_ESTAVEL',     'Angina estável',         'SINTOMA', 15, '{SINTOMAS_MODERADOS_HAS}');
SELECT cfg_fator('CEFALEIA_INTENSA',   'Cefaleia intensa',       'SINTOMA', 15, '{ALARME_HAS,SINAIS_GRAVES_PNAR}');
SELECT cfg_fator('DISTURBIO_VISUAL',   'Distúrbios visuais',     'SINTOMA', 15, '{ALARME_HAS,SINAIS_GRAVES_PNAR}');
SELECT cfg_fator('SONOLENCIA',         'Sonolência',             'SINTOMA', 15, '{ALARME_HAS,SINTOMAS_AGUDOS_DM}');
SELECT cfg_fator('CONFUSAO_MENTAL',    'Confusão / alteração do estado mental', 'SINTOMA', 15, '{ALARME_HAS,SINTOMAS_AGUDOS_DM,CRITICO_TB,CRITICO_COVID}');
SELECT cfg_fator('ANGINA_INSTAVEL',    'Angina instável',        'SINTOMA', 15, '{ALARME_HAS}');
SELECT cfg_fator('ARRITMIA',           'Arritmia',               'SINAL',   15, '{ALARME_HAS}');
SELECT cfg_fator('HIPOTENSAO',         'Hipotensão sintomática', 'SINAL',   15, '{ALARME_HAS}');
SELECT cfg_fator('TAQUICARDIA',        'Taquicardia',            'SINAL',   15, '{ALARME_HAS}');
SELECT cfg_fator('DESCONFORTO_RESPIRATORIO', 'Desconforto respiratório', 'SINTOMA', 15, '{ALARME_HAS}');
SELECT cfg_fator('DEFICIT_MOTOR',      'Déficit motor',          'SINAL',   15, '{ALARME_HAS}');
SELECT cfg_fator('EDEMA_MMII',         'Edema de membros inferiores', 'SINAL', 15, '{MODERADO_PNAR}');
-- DM
SELECT cfg_fator('ACANTOSE_NIGRICANS', 'Acantose nigricans',     'SINAL',   NULL, '{}');
SELECT cfg_fator('POLIURIA',           'Poliúria',               'SINTOMA', 15, '{DESCOMPENSACAO_DM}');
SELECT cfg_fator('POLIDIPSIA',         'Polidipsia',             'SINTOMA', 15, '{DESCOMPENSACAO_DM}');
SELECT cfg_fator('POLIFAGIA',          'Polifagia',              'SINTOMA', 15, '{DESCOMPENSACAO_DM}');
SELECT cfg_fator('ITU_VAGINOSE_REPETICAO', 'ITU / vaginose de repetição', 'SINTOMA', 90, '{DESCOMPENSACAO_DM}');
SELECT cfg_fator('VOMITOS_PERSISTENTES', 'Vômitos persistentes / desidratação', 'SINTOMA', 15, '{SINTOMAS_AGUDOS_DM}');
SELECT cfg_fator('DOR_ABDOMINAL',      'Dor abdominal',          'SINTOMA', 15, '{SINTOMAS_AGUDOS_DM}');
SELECT cfg_fator('TAQUIPNEIA',         'Taquipneia / hálito cetônico', 'SINAL', 15, '{SINTOMAS_AGUDOS_DM}');
-- PNAR
SELECT cfg_fator('EDEMA_DISCRETO',     'Edema discreto',         'SINAL',   15, '{}');
SELECT cfg_fator('NAUSEAS',            'Náuseas sem desidratação', 'SINTOMA', 15, '{}');
SELECT cfg_fator('REDUCAO_LEVE_MF',    'Redução leve de movimentos fetais', 'SINTOMA', 15, '{MODERADO_PNAR}');
SELECT cfg_fator('CEFALEIA_OCASIONAL', 'Cefaleia ocasional',     'SINTOMA', 15, '{MODERADO_PNAR}');
SELECT cfg_fator('DOR_EPIGASTRICA',    'Dor epigástrica',        'SINTOMA', 15, '{SINAIS_GRAVES_PNAR}');
SELECT cfg_fator('OLIGURIA',           'Oligúria',               'SINAL',   15, '{SINAIS_GRAVES_PNAR}');
SELECT cfg_fator('REDUCAO_ACENTUADA_MF', 'Redução acentuada de movimentos fetais', 'SINTOMA', 15, '{SINAIS_GRAVES_PNAR}');
SELECT cfg_fator('MF_AUSENTES',        'Movimentos fetais ausentes / redução grave', 'SINTOMA', 15, '{CRITICO_PNAR}');
SELECT cfg_fator('CONVULSAO',          'Convulsão',              'SINAL',   15, '{CRITICO_PNAR}');
-- TB
SELECT cfg_fator('TOSSE_OCASIONAL',    'Tosse ocasional (< 3 semanas)', 'SINTOMA', 15, '{}');
SELECT cfg_fator('TOSSE_3_SEMANAS',    'Tosse > 3 semanas',      'SINTOMA', 15, '{MODERADO_TB}');
SELECT cfg_fator('EMAGRECIMENTO_5_10', 'Emagrecimento 5–10%',    'SINAL',   30, '{MODERADO_TB}');
SELECT cfg_fator('SUDORESE_NOTURNA',   'Sudorese noturna ocasional', 'SINTOMA', 15, '{MODERADO_TB}');
SELECT cfg_fator('FEBRE_VESPERTINA',   'Febre vespertina',       'SINTOMA', 15, '{MODERADO_TB}');
SELECT cfg_fator('FADIGA',             'Fadiga',                 'SINTOMA', 15, '{MODERADO_TB}');
SELECT cfg_fator('HEMOPTISE',          'Hemoptise',              'SINTOMA', 15, '{GRAVE_TB}');
SELECT cfg_fator('DISPNEIA_MODERADA',  'Dispneia moderada',      'SINTOMA', 15, '{GRAVE_TB}');
SELECT cfg_fator('EMAGRECIMENTO_10',   'Emagrecimento > 10%',    'SINAL',   30, '{GRAVE_TB}');
SELECT cfg_fator('SUDORESE_PROFUSA',   'Sudorese profusa',       'SINTOMA', 15, '{GRAVE_TB}');
SELECT cfg_fator('DOR_TORACICA',       'Dor torácica',           'SINTOMA', 15, '{GRAVE_TB,ALARME_HAS,GRAVE_COVID}');
SELECT cfg_fator('CAQUEXIA',           'Caquexia',               'SINAL',   30, '{GRAVE_TB}');
SELECT cfg_fator('DISPNEIA_REPOUSO',   'Dispneia em repouso / ao mínimo esforço', 'SINTOMA', 15, '{CRITICO_TB,GRAVE_COVID}');
SELECT cfg_fator('HEMOPTISE_ABUNDANTE','Hemoptise abundante',    'SINTOMA', 15, '{CRITICO_TB}');
SELECT cfg_fator('FEBRE_ALTA_PERSISTENTE', 'Febre alta persistente', 'SINTOMA', 15, '{CRITICO_TB}');
-- COVID-19
SELECT cfg_fator('TOSSE',              'Tosse',                  'SINTOMA', 15, '{}');
SELECT cfg_fator('CORIZA',             'Coriza',                 'SINTOMA', 15, '{}');
SELECT cfg_fator('ANOSMIA_AGEUSIA',    'Anosmia / ageusia',      'SINTOMA', 15, '{}');
SELECT cfg_fator('FEBRE_38_5_2_DIAS',  'Febre >= 38,5 °C por > 2 dias', 'SINTOMA', 15, '{MODERADO_COVID}');
SELECT cfg_fator('TOSSE_PERSISTENTE',  'Tosse persistente',      'SINTOMA', 15, '{MODERADO_COVID}');
SELECT cfg_fator('DISPNEIA_LEVE',      'Dispneia leve / ao esforço', 'SINTOMA', 15, '{MODERADO_COVID}');
SELECT cfg_fator('PROSTRACAO',         'Prostração',             'SINTOMA', 15, '{MODERADO_COVID}');
SELECT cfg_fator('CIANOSE',            'Cianose',                'SINAL',   15, '{GRAVE_COVID}');
SELECT cfg_fator('QUEDA_SPO2_MARCHA',  'Queda > 3% da SpO2 na marcha', 'SINAL', 15, '{CRITICO_COVID}');

-- -----------------------------------------------------------------------------
-- Dimensões comuns às cinco matrizes (B, C, D e psicológicos em E)
-- -----------------------------------------------------------------------------
DO $$
DECLARE
    l text;
    c int;
BEGIN
    FOREACH l IN ARRAY ARRAY['HAS','DM','PNAR','TB','COVID'] LOOP
        -- B · Vulnerabilidade clínica (0 · 1 · 3 · 5)
        c := cfg_criterio(l, 'B', '1 doença crônica controlada', 1,
                          'Dislipidemia, tabagismo, alcoolismo, obesidade');
        PERFORM cfg_regra(c, c_grupo('FATOR_RISCO_CRONICO'));

        c := cfg_criterio(l, 'B', 'Mais de 1 doença crônica ou complicações', 3,
                          'Lista B da matriz ' || l || ' ou 2+ fatores de risco crônicos');
        PERFORM cfg_regra(c, c_grupo('LISTA_B_' || l));
        PERFORM cfg_regra(c, c_contagem('FATOR_RISCO_CRONICO', '>=', 2));

        c := cfg_criterio(l, 'B', 'Condição aguda recente', 5,
                          '2 consultas de urgência e/ou 1 internação nos últimos 6 meses');
        PERFORM cfg_regra(c, c_evento('URGENCIA',   '>=', 2, 4320));
        PERFORM cfg_regra(c, c_evento('INTERNACAO', '>=', 1, 4320));

        -- C · Barreiras e fragilidade (0 · 2 · 4)
        c := cfg_criterio(l, 'C', 'Barreiras moderadas', 2,
                          'Dificuldade de transporte, baixa escolaridade, risco alimentar');
        PERFORM cfg_regra(c, c_grupo('BARREIRA_MODERADA'));
        c := cfg_criterio(l, 'C', 'Barreiras graves', 4,
                          'Isolamento social, extrema pobreza, analfabetismo, situação de rua, desemprego');
        PERFORM cfg_regra(c, c_grupo('BARREIRA_GRAVE'));

        -- D · Risco comportamental / adesão (0 · 2 · 4), a partir do 2º contato
        c := cfg_criterio(l, 'D', 'Adesão parcial', 2, '50–79% das orientações cumpridas');
        PERFORM cfg_regra(c, c_adesao('>=', 50), c_adesao('<', 80));
        c := cfg_criterio(l, 'D', 'Falta de adesão ou abandono', 4,
                          '< 50% das orientações cumpridas ou autocuidado comprometido (seção 13)');
        PERFORM cfg_regra(c, c_adesao('<', 50));
        PERFORM cfg_regra(c, c_fator('AUTOCUIDADO_COMPROMETIDO'));

        -- E · Fatores psicológicos (+2), aditivo
        c := cfg_criterio(l, 'E', 'Fatores psicológicos', 2,
                          'Ansiedade, depressão, transtornos mentais, limitação intelectual', 'E_PSICOLOGICO');
        PERFORM cfg_regra(c, c_grupo('PSICOLOGICO'));
    END LOOP;
END $$;

-- -----------------------------------------------------------------------------
-- HAS · matriz HAS v2 (capítulo 8.1)
-- -----------------------------------------------------------------------------
DO $$
DECLARE c int; g int;
BEGIN
    c := cfg_criterio('HAS', 'A', 'Leve', 1,
        'Estágio 1 (PAS 140–159 e/ou PAD 90–99) ou assintomático / sintomas inespecíficos');
    PERFORM cfg_regra(c, c_sempre());

    c := cfg_criterio('HAS', 'A', 'Moderado', 2,
        'Estágio 2 (média das 3 últimas: PAS >= 160 e/ou PAD >= 100) ou palpitações, cefaleia moderada, nucalgia intensa, angina estável');
    PERFORM cfg_regra(c, c_media('PAS', '>=', 160, NULL, 3, 4320));
    PERFORM cfg_regra(c, c_media('PAD', '>=', 100, NULL, 3, 4320));
    PERFORM cfg_regra(c, c_grupo('SINTOMAS_MODERADOS_HAS'));

    c := cfg_criterio('HAS', 'A', 'Grave', 4,
        'Estágio 3: PAS >= 180 e/ou PAD >= 110 (última ou pior em 72 h)');
    PERFORM cfg_regra(c, c_ultima('PAS', '>=', 180, NULL, 4320));
    PERFORM cfg_regra(c, c_pior('PAS', '>=', 180, 72));
    PERFORM cfg_regra(c, c_ultima('PAD', '>=', 110, NULL, 4320));
    PERFORM cfg_regra(c, c_pior('PAD', '>=', 110, 72));

    c := cfg_criterio('HAS', 'A', 'Crítico', 6,
        'Estágio 3+: >= 180/110 com sintomas de alarme / LOA');
    PERFORM cfg_regra(c, c_pior('PAS', '>=', 180, 72), c_grupo('ALARME_HAS'));
    PERFORM cfg_regra(c, c_pior('PAD', '>=', 110, 72), c_grupo('ALARME_HAS'));

    -- E · customizáveis (gestação = 0 nesta fila: roteamento ao PNAR)
    c := cfg_criterio('HAS', 'E', 'Idade >= 60 anos', 2, 'Idade >= 60 anos', 'E_IDADE');
    PERFORM cfg_regra(c, c_idade('>=', 60));
    c := cfg_criterio('HAS', 'E', 'HEARTS alto', 3, 'Risco cardiovascular alto (HEARTS) – CONFIRMAR', 'E_HEARTS');
    PERFORM cfg_regra(c, c_fator('RCV_ALTO'));
    c := cfg_criterio('HAS', 'E', 'HEARTS muito alto', 5, 'Risco cardiovascular muito alto (HEARTS) – CONFIRMAR', 'E_HEARTS');
    PERFORM cfg_regra(c, c_fator('RCV_MUITO_ALTO'));

    -- Gatilhos
    g := cfg_gatilho('HAS', 'HIPERDIA_160_100',
        'Alerta HIPERDIA >= 160/100: avaliação na APS em até 72 h (sem pontos extras)', 'NAVEGACAO_APS', 72);
    PERFORM cfg_regra_gatilho(g, c_media('PAS', '>=', 160, NULL, 3, 4320));
    PERFORM cfg_regra_gatilho(g, c_media('PAD', '>=', 100, NULL, 3, 4320));

    g := cfg_gatilho('HAS', 'HAS_PESO_EDEMA',
        'Ganho > 2 kg/semana ou edema de MMII: avaliação na APS em até 72 h', 'NAVEGACAO_APS', 72);
    PERFORM cfg_regra_gatilho(g, c_variacao('PESO', 'AUMENTO', 'ABS', '>', 2, NULL, 168));
    PERFORM cfg_regra_gatilho(g, c_fator('EDEMA_MMII'));

    g := cfg_gatilho('HAS', 'ROTEAMENTO_PNAR',
        'Gestante com HAS crônica (O10/O11), DMG (O24) ou pré-eclâmpsia: vale 0 ponto na HAS', 'ROTEAMENTO', 72, 'PNAR');
    PERFORM cfg_regra_gatilho(g, c_grupo('GESTACAO_ROTEAMENTO'));
END $$;

-- -----------------------------------------------------------------------------
-- DM · matriz DM v2 (capítulo 8.2)
-- -----------------------------------------------------------------------------
DO $$
DECLARE c int; g int;
BEGIN
    c := cfg_criterio('DM', 'A', 'Leve', 1, 'DM sem insulina e clinicamente estável; acantose nigricans');
    PERFORM cfg_regra(c, c_sempre());

    c := cfg_criterio('DM', 'A', 'Moderado', 2,
        'Insulina sem LOA; descompensação (poliúria, polidipsia, polifagia, ITU/vaginose de repetição); perda de peso >= 5% em 6–12 meses; HbA1c 7–9%');
    PERFORM cfg_regra(c, c_fator('USO_INSULINA'));
    PERFORM cfg_regra(c, c_grupo('DESCOMPENSACAO_DM'));
    PERFORM cfg_regra(c, c_variacao('PESO', 'QUEDA', 'PCT', '>=', 5, NULL, 8760));
    PERFORM cfg_regra(c, c_ultima('HBA1C', '>', 7, NULL, 8760), c_ultima('HBA1C', '<=', 9, NULL, 8760));

    c := cfg_criterio('DM', 'A', 'Grave', 4,
        'Insulina ou DM2 com LOA (nefropatia, retinopatia, neuropatia, pé diabético, amputação); HbA1c > 9%');
    PERFORM cfg_regra(c, c_grupo('LOA_DM'));
    PERFORM cfg_regra(c, c_ultima('HBA1C', '>', 9, NULL, 8760));

    c := cfg_criterio('DM', 'A', 'Crítico', 6,
        'Glicemia capilar > 300 mg/dL com sintomas agudos ou hipoglicemia < 54 mg/dL (última/pior em 72 h)');
    PERFORM cfg_regra(c, c_pior('GLIC_CAPILAR', '>', 300, 72), c_grupo('SINTOMAS_AGUDOS_DM'));
    PERFORM cfg_regra(c, c_pior('GLIC_CAPILAR', '<', 54, 72));

    c := cfg_criterio('DM', 'E', 'Idade >= 60 anos', 2, 'Idade >= 60 anos', 'E_IDADE');
    PERFORM cfg_regra(c, c_idade('>=', 60));

    -- Alerta que NÃO fecha 6 sozinho: navegação à APS (glicemia extrema sobe à supervisão em 24 h, 9.2)
    g := cfg_gatilho('DM', 'GLICEMIA_ALERTA',
        'Glicemia de alerta (jejum > 200; capilar > 240 ou < 60; > 250 se <= 17 anos): navegação à APS',
        'NAVEGACAO_APS', 24);
    PERFORM cfg_regra_gatilho(g, c_ultima('GLIC_JEJUM', '>', 200, NULL, 72));
    PERFORM cfg_regra_gatilho(g, c_pior('GLIC_CAPILAR', '>', 240, 72), c_idade('>=', 18));
    PERFORM cfg_regra_gatilho(g, c_pior('GLIC_CAPILAR', '>', 250, 72), c_idade('<=', 17));
    PERFORM cfg_regra_gatilho(g, c_pior('GLIC_CAPILAR', '<', 60, 72));

    g := cfg_gatilho('DM', 'ROTEAMENTO_PNAR',
        'Gestante com DMG (O24), HAS crônica ou pré-eclâmpsia: vale 0 ponto no DM', 'ROTEAMENTO', 72, 'PNAR');
    PERFORM cfg_regra_gatilho(g, c_grupo('GESTACAO_ROTEAMENTO'));
END $$;

-- -----------------------------------------------------------------------------
-- PNAR · gestação de alto risco (capítulo 8.3)
-- -----------------------------------------------------------------------------
DO $$
DECLARE c int;
BEGIN
    c := cfg_criterio('PNAR', 'A', 'Leve', 1,
        'Edema discreto; náuseas sem desidratação; movimentos fetais normais');
    PERFORM cfg_regra(c, c_sempre());

    c := cfg_criterio('PNAR', 'A', 'Moderado', 2,
        'PA 140–159/90–109; proteinúria 1+; DMG controlada com dieta; redução leve de MF; edema de MMII; cefaleia ocasional');
    PERFORM cfg_regra(c, c_ultima('PAS', '>=', 140, NULL, 720));
    PERFORM cfg_regra(c, c_ultima('PAD', '>=', 90,  NULL, 720));
    PERFORM cfg_regra(c, c_ultima('PROTEINURIA', '>=', 1, NULL, 720));
    PERFORM cfg_regra(c, c_fator('DMG'));
    PERFORM cfg_regra(c, c_grupo('MODERADO_PNAR'));

    c := cfg_criterio('PNAR', 'A', 'Grave', 4,
        'Pré-eclâmpsia sem crise: proteinúria >= 2+, cefaleia intensa, distúrbios visuais, dor epigástrica, oligúria, redução acentuada de MF; DMG descompensada ou em fármaco');
    PERFORM cfg_regra(c, c_fator('PRE_ECLAMPSIA'));
    PERFORM cfg_regra(c, c_ultima('PROTEINURIA', '>=', 2, NULL, 720));
    PERFORM cfg_regra(c, c_grupo('SINAIS_GRAVES_PNAR'));
    PERFORM cfg_regra(c, c_fator('DMG'), c_grupo('FARMACO_DM'));

    c := cfg_criterio('PNAR', 'A', 'Crítico', 6,
        'PA >= 160/110; proteinúria 3+; SpO2 < 94%; MF ausentes; convulsão; oligúria < 500 mL/dia: navegação imediata à maternidade');
    PERFORM cfg_regra(c, c_pior('PAS', '>=', 160, 72));
    PERFORM cfg_regra(c, c_pior('PAD', '>=', 110, 72));
    PERFORM cfg_regra(c, c_pior('PROTEINURIA', '>=', 3, 72));
    PERFORM cfg_regra(c, c_pior('SPO2', '<', 94, 72));
    PERFORM cfg_regra(c, c_pior('DIURESE_24H', '<', 500, 72));
    PERFORM cfg_regra(c, c_grupo('CRITICO_PNAR'));

    -- E · idade materna <= 19 ou >= 35 (pontuação não informada no texto: CONFIRMAR)
    c := cfg_criterio('PNAR', 'E', 'Idade materna de risco', 2, 'Idade materna <= 19 ou >= 35 anos (CONFIRMAR pontos)', 'E_IDADE');
    PERFORM cfg_regra(c, c_idade('<=', 19));
    PERFORM cfg_regra(c, c_idade('>=', 35));
END $$;

-- -----------------------------------------------------------------------------
-- TB · tuberculose (capítulo 8.4)
-- -----------------------------------------------------------------------------
DO $$
DECLARE c int; g int;
BEGIN
    c := cfg_criterio('TB', 'A', 'Leve', 1, 'Tosse ocasional (< 3 semanas); sem febre, emagrecimento ou sudorese noturna');
    PERFORM cfg_regra(c, c_sempre());

    c := cfg_criterio('TB', 'A', 'Moderado', 2,
        'Tosse > 3 semanas; emagrecimento 5–10%; sudorese noturna ocasional; febre vespertina; fadiga');
    PERFORM cfg_regra(c, c_grupo('MODERADO_TB'));
    PERFORM cfg_regra(c, c_variacao('PESO', 'QUEDA', 'PCT', 'ENTRE', 5, 10, 4320));

    c := cfg_criterio('TB', 'A', 'Grave', 4,
        'Hemoptise; dispneia moderada; emagrecimento > 10%; sudorese profusa; dor torácica; caquexia');
    PERFORM cfg_regra(c, c_grupo('GRAVE_TB'));
    PERFORM cfg_regra(c, c_variacao('PESO', 'QUEDA', 'PCT', '>', 10, NULL, 4320));

    c := cfg_criterio('TB', 'A', 'Crítico', 6,
        'Dispneia em repouso; hemoptise abundante; SpO2 < 92%; febre alta persistente; alteração do estado mental');
    PERFORM cfg_regra(c, c_grupo('CRITICO_TB'));
    PERFORM cfg_regra(c, c_pior('SPO2', '<', 92, 72));

    c := cfg_criterio('TB', 'E', 'Idade < 5 ou >= 60 anos', 2, 'Idade < 5 ou >= 60 anos', 'E_IDADE');
    PERFORM cfg_regra(c, c_idade('<', 5));
    PERFORM cfg_regra(c, c_idade('>=', 60));
    c := cfg_criterio('TB', 'E', 'Gestação e/ou HIV', 4, 'Gestação e/ou HIV (B20–B24)', 'E_GESTACAO_HIV');
    PERFORM cfg_regra(c, c_grupo('GESTACAO'));
    PERFORM cfg_regra(c, c_grupo('HIV'));

    g := cfg_gatilho('TB', 'FALTOSO_TDO',
        'Faltoso de TDO ou BAAR persistente no 2º/4º mês: prioridade alta automática', 'PRIORIDADE_ALTA');
    PERFORM cfg_regra_gatilho(g, c_fator('FALTOSO_TDO'));
    PERFORM cfg_regra_gatilho(g, c_fator('BAAR_PERSISTENTE'));
END $$;

-- -----------------------------------------------------------------------------
-- COVID-19 (capítulo 8.5)
-- -----------------------------------------------------------------------------
DO $$
DECLARE c int; g int;
BEGIN
    c := cfg_criterio('COVID', 'A', 'Leve', 1,
        'Tosse, coriza, dor de garganta, febre < 38,5 °C ou ausente, mialgia, fadiga, anosmia, ageusia');
    PERFORM cfg_regra(c, c_sempre());

    c := cfg_criterio('COVID', 'A', 'Moderado', 2,
        'Febre >= 38,5 °C por > 2 dias; tosse persistente; dispneia leve/ao esforço; prostração');
    PERFORM cfg_regra(c, c_grupo('MODERADO_COVID'));

    c := cfg_criterio('COVID', 'A', 'Grave', 4,
        'Dispneia em repouso ou ao mínimo esforço; dor torácica persistente; SpO2 <= 94%; cianose');
    PERFORM cfg_regra(c, c_grupo('GRAVE_COVID'));
    PERFORM cfg_regra(c, c_pior('SPO2', '<=', 94, 72));

    c := cfg_criterio('COVID', 'A', 'Crítico', 6,
        'SpO2 < 92% (ou queda > 3% na marcha); FR > 30; PAS < 90; alteração do estado mental');
    PERFORM cfg_regra(c, c_pior('SPO2', '<', 92, 72));
    PERFORM cfg_regra(c, c_pior('FR', '>', 30, 72));
    PERFORM cfg_regra(c, c_pior('PAS', '<', 90, 72));
    PERFORM cfg_regra(c, c_grupo('CRITICO_COVID'));

    c := cfg_criterio('COVID', 'E', 'Idade >= 60 anos', 2, 'Idade >= 60 anos', 'E_IDADE');
    PERFORM cfg_regra(c, c_idade('>=', 60));
    c := cfg_criterio('COVID', 'E', 'Gestação / puerpério', 4, 'Gestante ou puérpera', 'E_GESTACAO');
    PERFORM cfg_regra(c, c_grupo('GESTACAO'));

    g := cfg_gatilho('COVID', 'COVID_NAVEGACAO_PRESENCIAL',
        'Quadro grave de COVID-19: navegação presencial', 'ALERTA_24H', 24);
    PERFORM cfg_regra_gatilho(g, c_grupo('GRAVE_COVID'));
    PERFORM cfg_regra_gatilho(g, c_pior('SPO2', '<=', 94, 72));
END $$;
