-- =============================================================================
-- Testes de cenário do motor de priorização (dados fictícios).
-- Linha do tempo simulada com SET telemon.agora: cada passo confere escore,
-- prioridade, modalidade, alertas e a fila do operador.
-- Executar com:  ./testes/rodar_testes.sh
-- =============================================================================
\set ON_ERROR_STOP 1
\set QUIET 1
SET client_min_messages = notice;
SET search_path = telemon, public;
SET timezone = 'America/Manaus';

CREATE SCHEMA IF NOT EXISTS teste;

CREATE OR REPLACE FUNCTION teste.ok(p_nome text, p_obtido anyelement, p_esperado anyelement)
RETURNS void LANGUAGE plpgsql AS $$
BEGIN
    IF p_obtido IS DISTINCT FROM p_esperado THEN
        RAISE EXCEPTION 'FALHOU: % (obtido: %, esperado: %)', p_nome, p_obtido, p_esperado;
    END IF;
    RAISE NOTICE 'ok   %', p_nome;
END $$;

CREATE OR REPLACE FUNCTION teste.atual(p_acomp bigint) RETURNS telemon.classificacao
LANGUAGE sql AS $$
    SELECT cl.* FROM telemon.classificacao cl
      JOIN telemon.acompanhamento a ON a.classificacao_atual_id = cl.id
     WHERE a.id = p_acomp
$$;

CREATE OR REPLACE FUNCTION teste.alerta(p_acomp bigint, p_tipo text, p_gatilho text DEFAULT NULL)
RETURNS text LANGUAGE sql AS $$
    SELECT al.status FROM telemon.alerta al
      LEFT JOIN telemon.gatilho g ON g.id = al.gatilho_id
     WHERE al.acompanhamento_id = p_acomp AND al.tipo = p_tipo
       AND (p_gatilho IS NULL OR g.codigo = p_gatilho)
     ORDER BY al.id DESC LIMIT 1
$$;

INSERT INTO unidade_saude VALUES ('0000001', 'UBS Exemplo (fictícia)', 'Norte');

\o /dev/null

-- -----------------------------------------------------------------------------
-- Ago/2026 · Lúcia (HAS, 50 anos): estável, prioridade BAIXA
-- -----------------------------------------------------------------------------
SET telemon.agora = '2026-08-10 09:00';
INSERT INTO cidadao (nome, data_nascimento, sexo, unidade_cnes)
VALUES ('Lúcia (fictícia)', '1976-02-01', 'F', '0000001') RETURNING id AS lucia \gset
INSERT INTO problema_condicao (cidadao_id, sistema, codigo, inicio_em) VALUES (:lucia, 'CID10', 'I10', '2020-01-01');
INSERT INTO medicao (cidadao_id, tipo, valor, medido_em, origem) VALUES
    (:lucia, 'PAS', 132, '2026-08-01 08:00', 'PEC'), (:lucia, 'PAD', 84, '2026-08-01 08:00', 'PEC');
INSERT INTO acompanhamento (cidadao_id, linha_cuidado, incluido_em)
VALUES (:lucia, 'HAS', '2026-08-10 09:00') RETURNING id AS lucia_has \gset
SET telemon.agora = '2026-08-15 10:00';
INSERT INTO contato (cidadao_id, realizado_em, modalidade, canal, sucesso)
VALUES (:lucia, '2026-08-15 10:00', 'SINCRONO', 'CHAMADA_VOZ', true);
SELECT teste.ok('Lúcia: escore 1 (só o piso da criticidade)', (teste.atual(:lucia_has)).escore, 1);
SELECT teste.ok('Lúcia: prioridade BAIXA', (teste.atual(:lucia_has)).prioridade, 'BAIXA');

-- -----------------------------------------------------------------------------
-- 02/11 · Maria (HAS, 67 anos) incluída pela extração mensal
-- -----------------------------------------------------------------------------
SET telemon.agora = '2026-11-02 09:00';
INSERT INTO cidadao (nome, data_nascimento, sexo, unidade_cnes)
VALUES ('Maria (fictícia)', '1959-05-10', 'F', '0000001') RETURNING id AS maria \gset
INSERT INTO problema_condicao (cidadao_id, sistema, codigo, inicio_em) VALUES
    (:maria, 'CID10', 'I10',   '2015-03-01'),
    (:maria, 'CID10', 'E78.5', '2018-06-01');
INSERT INTO medicao (cidadao_id, tipo, valor, medido_em, origem) VALUES
    (:maria, 'PAS', 150, '2026-10-05 09:00', 'PEC'), (:maria, 'PAD', 94, '2026-10-05 09:00', 'PEC'),
    (:maria, 'PAS', 148, '2026-10-12 09:00', 'PEC'), (:maria, 'PAD', 92, '2026-10-12 09:00', 'PEC'),
    (:maria, 'PAS', 152, '2026-10-19 09:00', 'PEC'), (:maria, 'PAD', 96, '2026-10-19 09:00', 'PEC');
INSERT INTO acompanhamento (cidadao_id, linha_cuidado, incluido_em)
VALUES (:maria, 'HAS', '2026-11-02 09:00') RETURNING id AS maria_has \gset

SELECT teste.ok('T0 Maria: A1 (estágio 1) + B1 (dislipidemia) + E2 (idade) = 4',
                (teste.atual(:maria_has)).escore, 4);
SELECT teste.ok('T0 Maria: prioridade BAIXA', (teste.atual(:maria_has)).prioridade, 'BAIXA');
SELECT teste.ok('T0 Maria: 1º contato é sempre síncrono (categoria NOVO)',
                (SELECT categoria FROM fn_situacao() WHERE acompanhamento_id = :maria_has), 'NOVO');
SELECT teste.ok('T0 Maria: modalidade do próximo contato = SINCRONO',
                (SELECT modalidade FROM fn_situacao() WHERE acompanhamento_id = :maria_has), 'SINCRONO');

-- -----------------------------------------------------------------------------
-- 03/11 · 1º contato síncrono: barreira de transporte, 4 orientações
-- -----------------------------------------------------------------------------
SET telemon.agora = '2026-11-03 10:00';
INSERT INTO contato (cidadao_id, realizado_em, modalidade, canal, sucesso, profissional)
VALUES (:maria, '2026-11-03 10:00', 'SINCRONO', 'CHAMADA_VOZ', true, 'Téc. enfermagem A')
RETURNING id AS c1 \gset
INSERT INTO achado (cidadao_id, fator, inicio_em, contato_id) VALUES
    (:maria, 'DIFICULDADE_TRANSPORTE', '2026-11-03 10:00', :c1);
INSERT INTO orientacao (cidadao_id, contato_id, descricao) VALUES
    (:maria, :c1, 'Tomar losartana 2x/dia'),
    (:maria, :c1, 'Medir PA 3x/semana e enviar'),
    (:maria, :c1, 'Reduzir sal'),
    (:maria, :c1, 'Caminhar 30 min 3x/semana');

SELECT teste.ok('T1 Maria: + C2 (transporte) = 6', (teste.atual(:maria_has)).escore, 6);
SELECT teste.ok('T1 Maria: sobe para MODERADA', (teste.atual(:maria_has)).prioridade, 'MODERADA');
SELECT teste.ok('T1 Maria: modalidade SINCRONO', (teste.atual(:maria_has)).modalidade, 'SINCRONO');
SELECT teste.ok('T1 Maria: próximo contato em 15 dias',
                (SELECT devido_sincrono FROM fn_situacao() WHERE acompanhamento_id = :maria_has),
                '2026-11-18 10:00'::timestamptz);

-- -----------------------------------------------------------------------------
-- Outros cidadãos incluídos no início de novembro
-- -----------------------------------------------------------------------------
-- Carlos (DM, 62 anos, insulina, baixa escolaridade): MODERADA
SET telemon.agora = '2026-11-01 08:00';
INSERT INTO cidadao (nome, data_nascimento, sexo, unidade_cnes)
VALUES ('Carlos (fictício)', '1964-03-03', 'M', '0000001') RETURNING id AS carlos \gset
INSERT INTO problema_condicao (cidadao_id, sistema, codigo, inicio_em) VALUES (:carlos, 'CIAP2', 'T90', '2019-01-01');
INSERT INTO achado (cidadao_id, fator, inicio_em) VALUES (:carlos, 'USO_INSULINA', '2024-01-01');
INSERT INTO acompanhamento (cidadao_id, linha_cuidado, incluido_em)
VALUES (:carlos, 'DM', '2026-11-01 08:00') RETURNING id AS carlos_dm \gset
SET telemon.agora = '2026-11-04 09:00';
INSERT INTO contato (cidadao_id, realizado_em, modalidade, canal, sucesso)
VALUES (:carlos, '2026-11-04 09:00', 'SINCRONO', 'CHAMADA_VOZ', true) RETURNING id AS c_carlos \gset
INSERT INTO achado (cidadao_id, fator, inicio_em, contato_id) VALUES (:carlos, 'BAIXA_ESCOLARIDADE', '2026-11-04 09:00', :c_carlos);
SELECT teste.ok('Carlos: A2 (insulina) + C2 + E2 = 6 MODERADA', (teste.atual(:carlos_dm)).escore, 6);

-- Pedro (TB, 45 anos)
SET telemon.agora = '2026-11-05 08:00';
INSERT INTO cidadao (nome, data_nascimento, sexo, unidade_cnes)
VALUES ('Pedro (fictício)', '1981-07-07', 'M', '0000001') RETURNING id AS pedro \gset
INSERT INTO problema_condicao (cidadao_id, sistema, codigo, inicio_em) VALUES (:pedro, 'CID10', 'A15.0', '2026-10-20');
INSERT INTO medicao (cidadao_id, tipo, valor, medido_em, origem) VALUES (:pedro, 'PESO', 70, '2026-10-20 08:00', 'PEC');
INSERT INTO acompanhamento (cidadao_id, linha_cuidado, incluido_em)
VALUES (:pedro, 'TB', '2026-11-05 08:00') RETURNING id AS pedro_tb \gset
SET telemon.agora = '2026-11-06 09:00';
INSERT INTO contato (cidadao_id, realizado_em, modalidade, canal, sucesso)
VALUES (:pedro, '2026-11-06 09:00', 'SINCRONO', 'CHAMADA_VOZ', true);
SELECT teste.ok('Pedro: escore 1, BAIXA', (teste.atual(:pedro_tb)).prioridade, 'BAIXA');

-- Ana (PNAR, 17 anos)
SET telemon.agora = '2026-11-10 08:00';
INSERT INTO cidadao (nome, data_nascimento, sexo, unidade_cnes)
VALUES ('Ana (fictícia)', '2009-04-04', 'F', '0000001') RETURNING id AS ana \gset
INSERT INTO problema_condicao (cidadao_id, sistema, codigo, inicio_em) VALUES (:ana, 'CIAP2', 'W84', '2026-09-01');
INSERT INTO acompanhamento (cidadao_id, linha_cuidado, incluido_em)
VALUES (:ana, 'PNAR', '2026-11-10 08:00') RETURNING id AS ana_pnar \gset
SET telemon.agora = '2026-11-12 10:00';
INSERT INTO contato (cidadao_id, realizado_em, modalidade, canal, sucesso)
VALUES (:ana, '2026-11-12 10:00', 'SINCRONO', 'CHAMADA_VIDEO', true) RETURNING id AS c_ana \gset
INSERT INTO medicao (cidadao_id, tipo, valor, medido_em, origem, contato_id) VALUES
    (:ana, 'PAS', 142, '2026-11-12 10:00', 'SIT', :c_ana), (:ana, 'PAD', 88, '2026-11-12 10:00', 'SIT', :c_ana);
SELECT teste.ok('Ana: A2 (PA >= 140) + E2 (idade <= 19) = 4 BAIXA', (teste.atual(:ana_pnar)).escore, 4);

-- -----------------------------------------------------------------------------
-- 16/11 · Maria envia PA pelo automonitoramento: estágio 2
-- -----------------------------------------------------------------------------
SET telemon.agora = '2026-11-16 20:00';
INSERT INTO medicao (cidadao_id, tipo, valor, medido_em, origem) VALUES
    (:maria, 'PAS', 168, '2026-11-14 08:00', 'AUTOMONITORAMENTO'), (:maria, 'PAD', 104, '2026-11-14 08:00', 'AUTOMONITORAMENTO'),
    (:maria, 'PAS', 172, '2026-11-15 08:00', 'AUTOMONITORAMENTO'), (:maria, 'PAD', 106, '2026-11-15 08:00', 'AUTOMONITORAMENTO'),
    (:maria, 'PAS', 165, '2026-11-16 08:00', 'AUTOMONITORAMENTO'), (:maria, 'PAD', 102, '2026-11-16 08:00', 'AUTOMONITORAMENTO');

SELECT teste.ok('T2a Maria: média 168/104 -> A2; escore 7', (teste.atual(:maria_has)).escore, 7);
SELECT teste.ok('T2a Maria: alerta HIPERDIA >= 160/100 aberto (navegação à APS em 72 h, sem pontos)',
                teste.alerta(:maria_has, 'GATILHO', 'HIPERDIA_160_100'), 'ABERTO');
SELECT teste.ok('T2a Maria: navegação é tarefa da supervisão, não fura a fila do operador',
                (SELECT categoria FROM fn_situacao() WHERE acompanhamento_id = :maria_has), 'ACOMPANHAMENTO');

-- -----------------------------------------------------------------------------
-- 17/11 · contato síncrono: adesão de 25% (1 de 4 orientações)
-- -----------------------------------------------------------------------------
SET telemon.agora = '2026-11-17 10:00';
INSERT INTO contato (cidadao_id, realizado_em, modalidade, canal, sucesso, profissional)
VALUES (:maria, '2026-11-17 10:00', 'SINCRONO', 'CHAMADA_VOZ', true, 'Téc. enfermagem A')
RETURNING id AS c2 \gset
-- supervisão registra a navegação
UPDATE alerta SET status = 'RESOLVIDO', resolvido_em = fn_agora(), conduta = 'Consulta na UBS agendada para 18/11'
 WHERE acompanhamento_id = :maria_has AND tipo = 'GATILHO' AND status = 'ABERTO';
SELECT teste.ok('T2b Maria: navegação HIPERDIA registrada pela supervisão',
                teste.alerta(:maria_has, 'GATILHO', 'HIPERDIA_160_100'), 'RESOLVIDO');
UPDATE orientacao SET status = CASE WHEN descricao LIKE 'Tomar%' THEN 'CUMPRIDA' ELSE 'NAO_CUMPRIDA' END,
                      avaliada_contato_id = :c2
 WHERE cidadao_id = :maria AND contato_id = :c1;
INSERT INTO orientacao (cidadao_id, contato_id, descricao) VALUES
    (:maria, :c2, 'Medir PA diariamente'), (:maria, :c2, 'Retirar medicação na UBS'), (:maria, :c2, 'Reduzir sal');

SELECT teste.ok('T2b Maria: adesão 25%', (teste.atual(:maria_has)).adesao_pct, 25.0);
SELECT teste.ok('T2b Maria: A2 + B1 + C2 + D4 + E2 = 11', (teste.atual(:maria_has)).escore, 11);
SELECT teste.ok('T2b Maria: prioridade ALTA', (teste.atual(:maria_has)).prioridade, 'ALTA');
SELECT teste.ok('T2b Maria: escore alto identificado DURANTE o contato já nasce resolvido',
                teste.alerta(:maria_has, 'ESCORE_ALTO'), 'RESOLVIDO');
SELECT teste.ok('T2b Maria: próximo contato (ALTA) em 7 dias',
                (SELECT devido_sincrono FROM fn_situacao() WHERE acompanhamento_id = :maria_has),
                '2026-11-24 10:00'::timestamptz);

-- -----------------------------------------------------------------------------
-- 18–19/11 · outros movimentos
-- -----------------------------------------------------------------------------
-- João (DM, 55 anos): incluído, ainda sem contato
SET telemon.agora = '2026-11-18 08:00';
INSERT INTO cidadao (nome, data_nascimento, sexo, unidade_cnes)
VALUES ('João (fictício)', '1971-01-15', 'M', '0000001') RETURNING id AS joao \gset
INSERT INTO problema_condicao (cidadao_id, sistema, codigo, inicio_em) VALUES
    (:joao, 'CID10', 'E11.9', '2017-01-01'), (:joao, 'CID10', 'I10', '2017-01-01');
INSERT INTO achado (cidadao_id, fator, inicio_em) VALUES (:joao, 'USO_INSULINA', '2023-05-01');
INSERT INTO acompanhamento (cidadao_id, linha_cuidado, incluido_em)
VALUES (:joao, 'DM', '2026-11-18 08:00') RETURNING id AS joao_dm \gset
SELECT teste.ok('João: A2 (insulina) + B3 (HAS na lista B do DM) = 5', (teste.atual(:joao_dm)).escore, 5);

-- Ana piora: PA 150/104 e cefaleia intensa -> A4 (sinal grave) -> MODERADA
SET telemon.agora = '2026-11-19 09:00';
INSERT INTO medicao (cidadao_id, tipo, valor, medido_em, origem) VALUES
    (:ana, 'PAS', 150, '2026-11-19 08:30', 'AUTOMONITORAMENTO'), (:ana, 'PAD', 104, '2026-11-19 08:30', 'AUTOMONITORAMENTO');
INSERT INTO achado (cidadao_id, fator, inicio_em) VALUES (:ana, 'CEFALEIA_INTENSA', '2026-11-19 08:30');
SELECT teste.ok('Ana: A4 + E2 = 6 MODERADA', (teste.atual(:ana_pnar)).prioridade, 'MODERADA');
SELECT teste.ok('Ana: piora desde o último contato -> RECLASSIFICADO',
                (SELECT categoria FROM fn_situacao() WHERE acompanhamento_id = :ana_pnar), 'RECLASSIFICADO');

-- Pedro falta ao TDO -> prioridade ALTA automática (gatilho), sem mudar o escore
SET telemon.agora = '2026-11-19 11:00';
INSERT INTO achado (cidadao_id, fator, inicio_em) VALUES (:pedro, 'FALTOSO_TDO', '2026-11-19 11:00');
SELECT teste.ok('Pedro: escore continua 1', (teste.atual(:pedro_tb)).escore, 1);
SELECT teste.ok('Pedro: prioridade ALTA forçada', (teste.atual(:pedro_tb)).prioridade, 'ALTA');
SELECT teste.ok('Pedro: alerta de 72 h aberto', teste.alerta(:pedro_tb, 'ESCORE_ALTO'), 'ABERTO');

-- Rosa (COVID, 72 anos, DM): incluída; 1ª ligação sem sucesso
SET telemon.agora = '2026-11-19 13:00';
INSERT INTO cidadao (nome, data_nascimento, sexo, unidade_cnes)
VALUES ('Rosa (fictícia)', '1954-09-09', 'F', '0000001') RETURNING id AS rosa \gset
INSERT INTO problema_condicao (cidadao_id, sistema, codigo, inicio_em) VALUES
    (:rosa, 'CID10', 'U07.1', '2026-11-17'), (:rosa, 'CID10', 'E11', '2010-01-01');
INSERT INTO achado (cidadao_id, fator, inicio_em) VALUES (:rosa, 'TOSSE', '2026-11-18 08:00');
INSERT INTO acompanhamento (cidadao_id, linha_cuidado, incluido_em, intervalo_pactuado_dias)
VALUES (:rosa, 'COVID', '2026-11-19 13:00', 1) RETURNING id AS rosa_covid \gset
SET telemon.agora = '2026-11-19 14:00';
INSERT INTO contato (cidadao_id, realizado_em, modalidade, canal, sucesso)
VALUES (:rosa, '2026-11-19 14:00', 'SINCRONO', 'CHAMADA_VOZ', false);
SELECT teste.ok('Rosa: A1 + B3 (DM) + E2 = 6 MODERADA', (teste.atual(:rosa_covid)).escore, 6);
SELECT teste.ok('Rosa: última tentativa falhou -> TENTATIVA',
                (SELECT categoria FROM fn_situacao() WHERE acompanhamento_id = :rosa_covid), 'TENTATIVA');

-- -----------------------------------------------------------------------------
-- 20/11 07:30 · Maria: PA 186/118 + cefaleia intensa e distúrbio visual
-- -----------------------------------------------------------------------------
SET telemon.agora = '2026-11-20 07:30';
INSERT INTO contato (cidadao_id, realizado_em, modalidade, canal, sucesso)
VALUES (:maria, '2026-11-20 07:00', 'ASSINCRONO', 'MENSAGEM', true) RETURNING id AS c3 \gset
INSERT INTO medicao (cidadao_id, tipo, valor, medido_em, origem, contato_id) VALUES
    (:maria, 'PAS', 186, '2026-11-20 07:00', 'AUTOMONITORAMENTO', :c3),
    (:maria, 'PAD', 118, '2026-11-20 07:00', 'AUTOMONITORAMENTO', :c3);
INSERT INTO achado (cidadao_id, fator, inicio_em, contato_id) VALUES
    (:maria, 'CEFALEIA_INTENSA', '2026-11-20 07:00', :c3),
    (:maria, 'DISTURBIO_VISUAL', '2026-11-20 07:00', :c3);

SELECT teste.ok('T3 Maria: criticidade 6 (>= 180/110 com sintomas de alarme)', (teste.atual(:maria_has)).pontos_a, 6);
SELECT teste.ok('T3 Maria: escore 15', (teste.atual(:maria_has)).escore, 15);
SELECT teste.ok('T3 Maria: alerta vital', (teste.atual(:maria_has)).alerta_vital, true);
SELECT teste.ok('T3 Maria: alerta de criticidade ABERTO', teste.alerta(:maria_has, 'CRITICIDADE_VITAL'), 'ABERTO');
SELECT teste.ok('T3 Maria: prazo de 24 h',
                (SELECT prazo_em FROM alerta WHERE acompanhamento_id = :maria_has AND tipo = 'CRITICIDADE_VITAL'),
                '2026-11-21 07:30'::timestamptz);
SELECT teste.ok('T3 Maria: dado novo gera nova navegação HIPERDIA (o dado antigo não gerava)',
                (SELECT count(*) FROM alerta al JOIN gatilho g ON g.id = al.gatilho_id
                  WHERE al.acompanhamento_id = :maria_has AND g.codigo = 'HIPERDIA_160_100')::int, 2);

-- -----------------------------------------------------------------------------
-- 20/11 08:00 · FILA DO OPERADOR
-- -----------------------------------------------------------------------------
\o
\echo
\echo '=== Fila do operador em 20/11/2026 08:00 – capacidade 6 ==='
SELECT posicao, categoria, cidadao, linhas, prioridade AS prio, escore, motivo
  FROM fn_fila_do_dia(6, '2026-11-20 08:00');
\o /dev/null

SELECT teste.ok('Fila(6): 1º = Maria (alerta 24 h)',
                (SELECT cidadao FROM fn_fila_do_dia(6, '2026-11-20 08:00') WHERE posicao = 1), 'Maria (fictícia)');
SELECT teste.ok('Fila(6): 2º = Pedro (alerta 72 h)',
                (SELECT cidadao FROM fn_fila_do_dia(6, '2026-11-20 08:00') WHERE posicao = 2), 'Pedro (fictício)');
SELECT teste.ok('Fila(6): 6 pessoas',
                (SELECT count(*) FROM fn_fila_do_dia(6, '2026-11-20 08:00'))::int, 6);
SELECT teste.ok('Fila(6): cota de tentativas (10% de 4 = 0) deixa Rosa de fora',
                (SELECT count(*) FROM fn_fila_do_dia(6, '2026-11-20 08:00') WHERE cidadao LIKE 'Rosa%')::int, 0);
SELECT teste.ok('Fila(8): sobra de vagas inclui Rosa',
                (SELECT count(*) FROM fn_fila_do_dia(8, '2026-11-20 08:00') WHERE cidadao LIKE 'Rosa%')::int, 1);
SELECT teste.ok('Fila(1): alertas entram mesmo acima da capacidade',
                (SELECT count(*) FROM fn_fila_do_dia(1, '2026-11-20 08:00'))::int, 2);

-- -----------------------------------------------------------------------------
-- 20/11 09:15 · contato síncrono com Maria; 09:40 conduta da supervisão
-- -----------------------------------------------------------------------------
SET telemon.agora = '2026-11-20 09:15';
INSERT INTO contato (cidadao_id, realizado_em, modalidade, canal, sucesso, profissional)
VALUES (:maria, '2026-11-20 09:15', 'SINCRONO', 'CHAMADA_VIDEO', true, 'Enf. supervisora B')
RETURNING id AS c4 \gset
SELECT teste.ok('T4 Maria: alerta vital CONTATADO dentro do prazo', teste.alerta(:maria_has, 'CRITICIDADE_VITAL'), 'CONTATADO');
UPDATE orientacao SET status = CASE WHEN descricao = 'Reduzir sal' THEN 'NAO_CUMPRIDA' ELSE 'CUMPRIDA' END,
                      avaliada_contato_id = :c4
 WHERE cidadao_id = :maria AND contato_id = :c2;
INSERT INTO orientacao (cidadao_id, contato_id, descricao) VALUES
    (:maria, :c4, 'Novo esquema anti-hipertensivo'), (:maria, :c4, 'Medir PA 2x/dia'), (:maria, :c4, 'Sinais de alarme: ir à UPA');

SET telemon.agora = '2026-11-20 09:40';
UPDATE alerta SET status = 'RESOLVIDO', resolvido_em = fn_agora(),
       conduta = 'Teleconsulta médica: ajuste terapêutico; sem LOA; orientada a procurar UPA se sintomas voltarem'
 WHERE acompanhamento_id = :maria_has AND tipo = 'CRITICIDADE_VITAL' AND status = 'CONTATADO';
UPDATE alerta SET status = 'RESOLVIDO', resolvido_em = fn_agora(), conduta = 'Retorno na UBS agendado para 22/11'
 WHERE acompanhamento_id = :maria_has AND tipo = 'GATILHO' AND status = 'ABERTO';
UPDATE achado SET fim_em = '2026-11-20 09:15'
 WHERE cidadao_id = :maria AND fator IN ('CEFALEIA_INTENSA','DISTURBIO_VISUAL');

SELECT teste.ok('T4 Maria: sem sintomas, PA ainda >= 180 em 72 h -> A4', (teste.atual(:maria_has)).pontos_a, 4);
SELECT teste.ok('T4 Maria: adesão 66,7% -> D2', (teste.atual(:maria_has)).pontos_d, 2);
SELECT teste.ok('T4 Maria: escore 11, segue ALTA', (teste.atual(:maria_has)).escore, 11);
SELECT teste.ok('T4 Maria: o mesmo dado não gera novo alerta vital',
                (SELECT count(*) FROM alerta WHERE acompanhamento_id = :maria_has AND tipo = 'CRITICIDADE_VITAL')::int, 1);

-- -----------------------------------------------------------------------------
-- Perda de seguimento (Rosa): 3 tentativas sem sucesso
-- -----------------------------------------------------------------------------
SET telemon.agora = '2026-11-20 14:00';
INSERT INTO contato (cidadao_id, realizado_em, modalidade, canal, sucesso) VALUES (:rosa, '2026-11-20 14:00', 'SINCRONO', 'CHAMADA_VOZ', false);
SELECT teste.ok('Rosa: 2 falhas ainda não é perda de seguimento',
                teste.alerta(:rosa_covid, 'PERDA_SEGUIMENTO'), NULL::text);
SET telemon.agora = '2026-11-21 14:00';
INSERT INTO contato (cidadao_id, realizado_em, modalidade, canal, sucesso) VALUES (:rosa, '2026-11-21 14:00', 'SINCRONO', 'MENSAGEM', false);
SELECT teste.ok('Rosa: 3 falhas -> pendência de perda de seguimento para a supervisão',
                teste.alerta(:rosa_covid, 'PERDA_SEGUIMENTO'), 'ABERTO');
SET telemon.agora = '2026-11-22 09:00';
INSERT INTO contato (cidadao_id, realizado_em, modalidade, canal, sucesso) VALUES (:rosa, '2026-11-22 09:00', 'SINCRONO', 'CHAMADA_VOZ', true);
SELECT teste.ok('Rosa: contato restabelecido resolve a pendência',
                teste.alerta(:rosa_covid, 'PERDA_SEGUIMENTO'), 'RESOLVIDO');

-- -----------------------------------------------------------------------------
-- DM: glicemia de alerta (sem pontos) e hipoglicemia (crítico)
-- -----------------------------------------------------------------------------
SET telemon.agora = '2026-11-21 08:00';
INSERT INTO medicao (cidadao_id, tipo, valor, medido_em, origem) VALUES (:joao, 'GLIC_CAPILAR', 255, '2026-11-21 07:30', 'AUTOMONITORAMENTO');
SELECT teste.ok('João: glicemia 255 não muda o escore (alerta não fecha 6 sozinho)', (teste.atual(:joao_dm)).escore, 5);
SELECT teste.ok('João: alerta de glicemia aberto', teste.alerta(:joao_dm, 'GATILHO', 'GLICEMIA_ALERTA'), 'ABERTO');
SET telemon.agora = '2026-11-21 22:00';
INSERT INTO medicao (cidadao_id, tipo, valor, medido_em, origem) VALUES (:joao, 'GLIC_CAPILAR', 48, '2026-11-21 21:50', 'AUTOMONITORAMENTO');
SELECT teste.ok('João: hipoglicemia 48 -> criticidade 6', (teste.atual(:joao_dm)).pontos_a, 6);
SELECT teste.ok('João: alerta vital aberto', teste.alerta(:joao_dm, 'CRITICIDADE_VITAL'), 'ABERTO');

-- -----------------------------------------------------------------------------
-- HAS em gestante: 0 ponto de gestação e roteamento ao PNAR
-- -----------------------------------------------------------------------------
SET telemon.agora = '2026-11-22 10:00';
INSERT INTO cidadao (nome, data_nascimento, sexo, unidade_cnes)
VALUES ('Bianca (fictícia)', '1996-06-06', 'F', '0000001') RETURNING id AS bianca \gset
INSERT INTO problema_condicao (cidadao_id, sistema, codigo, inicio_em) VALUES
    (:bianca, 'CID10', 'I10', '2022-01-01'), (:bianca, 'CID10', 'O10.0', '2026-10-01');
INSERT INTO acompanhamento (cidadao_id, linha_cuidado, incluido_em)
VALUES (:bianca, 'HAS', '2026-11-22 10:00') RETURNING id AS bianca_has \gset
SELECT teste.ok('Bianca: gestação vale 0 na HAS (escore 1)', (teste.atual(:bianca_has)).escore, 1);
SELECT teste.ok('Bianca: pendência de roteamento ao PNAR', teste.alerta(:bianca_has, 'GATILHO', 'ROTEAMENTO_PNAR'), 'ABERTO');
SELECT teste.ok('Bianca: roteamento é decisão da supervisão (não entra na fila)',
                (SELECT categoria FROM fn_situacao() WHERE acompanhamento_id = :bianca_has), 'NOVO');

-- -----------------------------------------------------------------------------
-- COVID-19 crítico: SpO2 91%
-- -----------------------------------------------------------------------------
SET telemon.agora = '2026-11-23 09:00';
INSERT INTO cidadao (nome, data_nascimento, sexo, unidade_cnes)
VALUES ('Sérgio (fictício)', '1980-12-12', 'M', '0000001') RETURNING id AS sergio \gset
INSERT INTO problema_condicao (cidadao_id, sistema, codigo, inicio_em) VALUES
    (:sergio, 'CID10', 'U07.1', '2026-11-20'), (:sergio, 'CID10', 'E66.0', '2015-01-01');
INSERT INTO acompanhamento (cidadao_id, linha_cuidado, incluido_em)
VALUES (:sergio, 'COVID', '2026-11-23 09:00') RETURNING id AS sergio_covid \gset
INSERT INTO medicao (cidadao_id, tipo, valor, medido_em, origem) VALUES (:sergio, 'SPO2', 91, '2026-11-23 08:50', 'AUTOMONITORAMENTO');
SELECT teste.ok('Sérgio: SpO2 91% -> criticidade 6', (teste.atual(:sergio_covid)).pontos_a, 6);
SELECT teste.ok('Sérgio: obesidade conta 3 na lista B da COVID', (teste.atual(:sergio_covid)).pontos_b, 3);
SELECT teste.ok('Sérgio: gatilho de navegação presencial', teste.alerta(:sergio_covid, 'GATILHO', 'COVID_NAVEGACAO_PRESENCIAL'), 'ABERTO');
SET telemon.agora = '2026-11-23 09:20';
INSERT INTO contato (cidadao_id, realizado_em, modalidade, canal, sucesso)
VALUES (:sergio, '2026-11-23 09:20', 'SINCRONO', 'CHAMADA_VOZ', true);
SELECT teste.ok('Sérgio: contato em 20 min -> alerta vital CONTATADO', teste.alerta(:sergio_covid, 'CRITICIDADE_VITAL'), 'CONTATADO');
SET telemon.agora = '2026-11-27 09:00';
INSERT INTO medicao (cidadao_id, tipo, valor, medido_em, origem) VALUES (:sergio, 'SPO2', 97, '2026-11-27 08:30', 'AUTOMONITORAMENTO');
SELECT teste.ok('Sérgio: SpO2 97% após 72 h -> criticidade volta a 1', (teste.atual(:sergio_covid)).pontos_a, 1);
SELECT teste.ok('Sérgio: alerta já contatado se resolve ao normalizar', teste.alerta(:sergio_covid, 'CRITICIDADE_VITAL'), 'RESOLVIDO');
SELECT teste.ok('Sérgio: gatilho já contatado se resolve ao normalizar',
                teste.alerta(:sergio_covid, 'GATILHO', 'COVID_NAVEGACAO_PRESENCIAL'), 'RESOLVIDO');

-- -----------------------------------------------------------------------------
-- TB: emagrecimento calculado pelo peso (70 -> 62 kg = 11,4%)
-- -----------------------------------------------------------------------------
SET telemon.agora = '2026-11-24 09:00';
INSERT INTO medicao (cidadao_id, tipo, valor, medido_em, origem) VALUES (:pedro, 'PESO', 62, '2026-11-24 08:00', 'SIT');
SELECT teste.ok('Pedro: perda de 11,4% do peso -> A4', (teste.atual(:pedro_tb)).pontos_a, 4);

-- -----------------------------------------------------------------------------
-- Linha sem matriz (sífilis na gestação): sem escore, cadência pactuada
-- -----------------------------------------------------------------------------
SET telemon.agora = '2026-11-24 10:00';
INSERT INTO cidadao (nome, data_nascimento, sexo, unidade_cnes)
VALUES ('Clara (fictícia)', '2001-01-01', 'F', '0000001') RETURNING id AS clara \gset
INSERT INTO acompanhamento (cidadao_id, linha_cuidado, incluido_em, intervalo_pactuado_dias)
VALUES (:clara, 'SIFILIS_GEST', '2026-11-24 10:00', 7) RETURNING id AS clara_sif \gset
SELECT teste.ok('Clara: linha sem matriz não é classificada', (teste.atual(:clara_sif)).id, NULL::bigint);
INSERT INTO contato (cidadao_id, realizado_em, modalidade, canal, sucesso)
VALUES (:clara, '2026-11-24 10:00', 'SINCRONO', 'CHAMADA_VOZ', true);
SELECT teste.ok('Clara: contato síncrono semanal (pactuado)',
                (SELECT devido_sincrono FROM fn_situacao() WHERE acompanhamento_id = :clara_sif),
                '2026-12-01 10:00'::timestamptz);

-- -----------------------------------------------------------------------------
-- 27/11 · Maria melhora e volta ao automonitoramento (BAIXA / assíncrono)
-- -----------------------------------------------------------------------------
SET telemon.agora = '2026-11-27 09:00';
INSERT INTO medicao (cidadao_id, tipo, valor, medido_em, origem) VALUES
    (:maria, 'PAS', 138, '2026-11-24 08:00', 'AUTOMONITORAMENTO'), (:maria, 'PAD', 86, '2026-11-24 08:00', 'AUTOMONITORAMENTO'),
    (:maria, 'PAS', 134, '2026-11-25 08:00', 'AUTOMONITORAMENTO'), (:maria, 'PAD', 84, '2026-11-25 08:00', 'AUTOMONITORAMENTO'),
    (:maria, 'PAS', 136, '2026-11-26 08:00', 'AUTOMONITORAMENTO'), (:maria, 'PAD', 82, '2026-11-26 08:00', 'AUTOMONITORAMENTO');
SELECT teste.ok('T5 Maria: PA controlada -> A1', (teste.atual(:maria_has)).pontos_a, 1);
SELECT teste.ok('T5 Maria: PA controlada não abre nova navegação HIPERDIA',
                teste.alerta(:maria_has, 'GATILHO', 'HIPERDIA_160_100'), 'RESOLVIDO');

SET telemon.agora = '2026-11-27 10:00';
INSERT INTO contato (cidadao_id, realizado_em, modalidade, canal, sucesso, profissional)
VALUES (:maria, '2026-11-27 10:00', 'SINCRONO', 'CHAMADA_VOZ', true, 'Téc. enfermagem A') RETURNING id AS c5 \gset
UPDATE orientacao SET status = 'CUMPRIDA', avaliada_contato_id = :c5 WHERE cidadao_id = :maria AND contato_id = :c4;
UPDATE achado SET fim_em = '2026-11-27 10:00', observacao = 'Filho passou a levá-la à UBS'
 WHERE cidadao_id = :maria AND fator = 'DIFICULDADE_TRANSPORTE';

SELECT teste.ok('T5 Maria: adesão 100% -> D0', (teste.atual(:maria_has)).pontos_d, 0);
SELECT teste.ok('T5 Maria: escore 4', (teste.atual(:maria_has)).escore, 4);
SELECT teste.ok('T5 Maria: volta para BAIXA', (teste.atual(:maria_has)).prioridade, 'BAIXA');
SELECT teste.ok('T5 Maria: modalidade ASSINCRONO (automonitoramento)', (teste.atual(:maria_has)).modalidade, 'ASSINCRONO');
SELECT teste.ok('T5 Maria: questionário em 15 dias',
                (SELECT devido_assincrono FROM fn_situacao() WHERE acompanhamento_id = :maria_has),
                '2026-12-12 10:00'::timestamptz);
SELECT teste.ok('T5 Maria: reavaliação síncrona trimestral',
                (SELECT devido_sincrono FROM fn_situacao() WHERE acompanhamento_id = :maria_has),
                '2027-02-25 10:00'::timestamptz);
SELECT teste.ok('T5 Maria: nenhum alerta pendente',
                (SELECT count(*) FROM alerta WHERE acompanhamento_id = :maria_has AND status IN ('ABERTO','CONTATADO'))::int, 0);

-- -----------------------------------------------------------------------------
-- 05/12 · rotina diária: janelas de tempo vencem sozinhas
-- -----------------------------------------------------------------------------
SET telemon.agora = '2026-12-05 06:00';
SELECT fn_reclassificar_todos() AS reclassificados \gset
SELECT teste.ok('Rotina: sintoma de Ana venceu (15 dias) -> volta a A2, BAIXA',
                (teste.atual(:ana_pnar)).prioridade, 'BAIXA');

-- -----------------------------------------------------------------------------
-- Encerramento por recusa bloqueia nova inclusão
-- -----------------------------------------------------------------------------
UPDATE acompanhamento SET status = 'ENCERRADO', desfecho = 'RECUSA' WHERE id = :lucia_has;
DO $$
BEGIN
    INSERT INTO telemon.acompanhamento (cidadao_id, linha_cuidado)
    SELECT id, 'HAS' FROM telemon.cidadao WHERE nome LIKE 'Lúcia%';
    RAISE EXCEPTION 'FALHOU: inclusão após recusa deveria ser bloqueada';
EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'FALHOU%' THEN RAISE; END IF;
    RAISE NOTICE 'ok   Recusa de TCLE bloqueia nova inclusão';
END $$;

DO $$
BEGIN
    INSERT INTO telemon.medicao (cidadao_id, tipo, valor, medido_em)
    SELECT id, 'PAS', 1600, '2026-11-01' FROM telemon.cidadao WHERE nome LIKE 'Maria%';
    RAISE EXCEPTION 'FALHOU: valor implausível deveria ser barrado';
EXCEPTION WHEN raise_exception THEN
    IF SQLERRM LIKE 'FALHOU%' THEN RAISE; END IF;
    RAISE NOTICE 'ok   Medição implausível (PAS 1600) barrada';
END $$;

-- -----------------------------------------------------------------------------
-- Relatórios
-- -----------------------------------------------------------------------------
\o
\echo
\echo '=== Histórico de classificações da Maria ==='
SELECT to_char(calculada_em, 'DD/MM HH24:MI') AS quando, motivo, a, b, c, d, e, escore, prioridade,
       CASE WHEN alerta_vital THEN 'SIM' ELSE '' END AS alerta_vital, modalidade, adesao_pct AS adesao
  FROM vw_historico_classificacao WHERE cidadao LIKE 'Maria%';

\echo '=== Alertas da Maria ==='
SELECT al.tipo, g.codigo AS gatilho, al.status, to_char(al.criado_em, 'DD/MM HH24:MI') AS criado,
       to_char(al.prazo_em, 'DD/MM HH24:MI') AS prazo, to_char(al.contatado_em, 'DD/MM HH24:MI') AS contatado,
       al.conduta
  FROM alerta al LEFT JOIN gatilho g ON g.id = al.gatilho_id
 WHERE al.acompanhamento_id = :maria_has ORDER BY al.id;

\echo '=== Indicador 5: contato no prazo ==='
SELECT * FROM vw_indicador_prazo;

\echo '=== Por que o Pedro está com essa pontuação? ==='
SELECT dimensao, nivel, pontos, motivos FROM vw_explicacao_atual WHERE cidadao LIKE 'Pedro%';

\echo
\echo 'TODOS OS TESTES PASSARAM'
