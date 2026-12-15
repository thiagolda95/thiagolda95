-- =============================================================================
-- Motor de priorização do Telemonitoramento na APS
-- 02 · Motor: avaliação das regras, cálculo do escore, reclassificação
--      automática (gatilhos de banco) e alertas com prazo.
--
-- Regra de cálculo (protocolo, item 6.2):
--   * A, B, C, D -> vale o nível mais grave presente
--   * E          -> aditiva (soma dos fatores presentes)
--   * Escore     =  A + B + C + D + E
--   * Faixas     -> BAIXA 0–5 · MODERADA 6–10 · ALTA > 10
--   * Criticidade = 6 -> alerta de 24 h, qualquer que seja o escore
-- =============================================================================

SET search_path = telemon, public;

-- -----------------------------------------------------------------------------
-- Tipos de retorno
-- -----------------------------------------------------------------------------
CREATE TYPE t_resultado_condicao AS (
    ok                  boolean,
    evidencia_em        timestamptz,   -- momento do dado que sustentou a condição
    evidencia_contato   bigint,        -- contato em que o dado foi coletado (se houver)
    valor               numeric,
    texto               text           -- explicação legível
);

CREATE TYPE t_calculo AS (
    matriz_id               int,
    pontos_a                int,
    pontos_b                int,
    pontos_c                int,
    pontos_d                int,
    pontos_e                int,
    escore                  int,
    nivel_criticidade       text,
    prioridade              text,
    prioridade_forcada      boolean,
    alerta_vital            boolean,
    evidencia_vital         timestamptz,
    evidencia_vital_contato bigint,
    evidencia_geral_contato bigint,
    modalidade              text,
    adesao_pct              numeric,
    gatilhos                jsonb,
    detalhe                 jsonb
);

-- -----------------------------------------------------------------------------
-- Utilidades
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_param(p_chave text) RETURNS numeric
LANGUAGE plpgsql STABLE AS $$
DECLARE v numeric;
BEGIN
    SELECT valor INTO v FROM parametro WHERE chave = p_chave;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Parâmetro "%" não cadastrado na tabela parametro', p_chave;
    END IF;
    RETURN v;
END $$;

CREATE OR REPLACE FUNCTION fn_normaliza_codigo(p text) RETURNS text
LANGUAGE sql IMMUTABLE AS $$ SELECT upper(regexp_replace(p, '[^A-Za-z0-9]', '', 'g')) $$;

CREATE OR REPLACE FUNCTION fn_comparar(v numeric, op text, v1 numeric, v2 numeric) RETURNS boolean
LANGUAGE sql IMMUTABLE AS $$
    SELECT coalesce(CASE op
        WHEN '>'     THEN v >  v1
        WHEN '>='    THEN v >= v1
        WHEN '<'     THEN v <  v1
        WHEN '<='    THEN v <= v1
        WHEN '='     THEN v =  v1
        WHEN 'ENTRE' THEN v BETWEEN v1 AND v2
    END, false)
$$;

-- -----------------------------------------------------------------------------
-- Fatores ativos de um cidadão numa data de referência:
--   * achados registrados (SIT/PEC), respeitando fim_em e a validade do fator
--   * Problemas e Condições ativos do PEC, traduzidos por CID-10/CIAP-2
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_fatores_ativos(p_cid bigint, p_ref timestamptz)
RETURNS TABLE (fator text, evidencia_em timestamptz, contato_id bigint, origem text)
LANGUAGE sql STABLE AS $$
    SELECT a.fator, a.inicio_em, a.contato_id, 'ACHADO'
      FROM achado a
      JOIN fator f ON f.codigo = a.fator
     WHERE a.cidadao_id = p_cid
       AND a.inicio_em <= p_ref
       AND (a.fim_em IS NULL OR a.fim_em > p_ref)
       AND (f.validade_dias IS NULL OR a.inicio_em > p_ref - make_interval(days => f.validade_dias))
    UNION ALL
    SELECT m.fator, coalesce(pc.inicio_em, pc.registrado_em), NULL::bigint,
           'PEC ' || pc.sistema || ' ' || pc.codigo
      FROM problema_condicao pc
      JOIN fator_codigo_clinico m
        ON m.sistema = pc.sistema
       AND fn_normaliza_codigo(pc.codigo) LIKE m.prefixo || '%'
     WHERE pc.cidadao_id = p_cid
       AND pc.situacao = 'ATIVO'
       AND coalesce(pc.inicio_em, pc.registrado_em) <= p_ref
       AND (pc.fim_em IS NULL OR pc.fim_em > p_ref)
$$;

-- -----------------------------------------------------------------------------
-- Adesão (seção 9.1): % de orientações cumpridas entre as avaliadas no contato
-- mais recente que avaliou orientações. Sem avaliação -> nenhuma linha
-- (1º contato: dimensão D ainda não se aplica).
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_adesao(p_cid bigint, p_acomp bigint, p_ref timestamptz)
RETURNS TABLE (pct numeric, avaliada_em timestamptz, contato_id bigint)
LANGUAGE sql STABLE AS $$
    WITH ultima AS (
        SELECT c.id, c.realizado_em
          FROM contato c
         WHERE c.cidadao_id = p_cid
           AND c.realizado_em <= p_ref
           AND EXISTS (SELECT 1 FROM orientacao o
                        WHERE o.avaliada_contato_id = c.id
                          AND (o.acompanhamento_id IS NULL OR o.acompanhamento_id = p_acomp))
         ORDER BY c.realizado_em DESC, c.id DESC
         LIMIT 1
    )
    SELECT round(100.0 * count(*) FILTER (WHERE o.status = 'CUMPRIDA') / count(*), 1),
           u.realizado_em, u.id
      FROM ultima u
      JOIN orientacao o ON o.avaliada_contato_id = u.id
     WHERE o.acompanhamento_id IS NULL OR o.acompanhamento_id = p_acomp
     GROUP BY u.realizado_em, u.id
$$;

-- -----------------------------------------------------------------------------
-- Avalia uma condição atômica.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_avaliar_condicao(c regra_condicao, p_cid bigint, p_acomp bigint, p_ref timestamptz)
RETURNS t_resultado_condicao
LANGUAGE plpgsql STABLE AS $$
DECLARE
    r       t_resultado_condicao;
    v_n     int;
    v_val   numeric;
    v_base  numeric;
    v_ev    timestamptz;
    v_ct    bigint;
    v_txt   text;
    v_ini   timestamptz := CASE WHEN c.janela_horas IS NULL THEN '-infinity'::timestamptz
                                ELSE p_ref - make_interval(hours => c.janela_horas) END;
    v_lim   text := CASE WHEN c.operador = 'ENTRE' THEN format('%s a %s', c.v1, c.v2)
                         WHEN c.operador IS NOT NULL THEN format('%s %s', c.operador, c.v1) END;
BEGIN
    r.ok := false;

    CASE c.tipo
    WHEN 'SEMPRE' THEN
        r.ok := true;
        r.texto := 'piso da dimensão';

    WHEN 'FATOR' THEN
        SELECT string_agg(DISTINCT f.fator, ', '), max(f.evidencia_em),
               (array_agg(f.contato_id ORDER BY f.evidencia_em DESC NULLS LAST))[1]
          INTO v_txt, v_ev, v_ct
          FROM fn_fatores_ativos(p_cid, p_ref) f
         WHERE f.fator = c.fator
            OR f.fator IN (SELECT g.fator FROM grupo_fator g WHERE g.grupo = c.grupo_fator);
        r.ok := v_txt IS NOT NULL;
        r.evidencia_em := v_ev;
        r.evidencia_contato := v_ct;
        r.texto := CASE WHEN r.ok THEN 'presente: ' || v_txt
                        ELSE 'ausente: ' || coalesce(c.fator, 'grupo ' || c.grupo_fator) END;

    WHEN 'CONTAGEM_FATORES' THEN
        SELECT count(DISTINCT f.fator), max(f.evidencia_em), string_agg(DISTINCT f.fator, ', ')
          INTO v_n, v_ev, v_txt
          FROM fn_fatores_ativos(p_cid, p_ref) f
         WHERE f.fator IN (SELECT g.fator FROM grupo_fator g WHERE g.grupo = c.grupo_fator);
        r.valor := v_n;
        r.ok := fn_comparar(v_n, c.operador, c.v1, c.v2);
        r.evidencia_em := v_ev;
        r.texto := format('%s fator(es) do grupo %s [%s]%s', v_n, c.grupo_fator, v_lim,
                          coalesce(': ' || v_txt, ''));

    WHEN 'MEDICAO' THEN
        IF c.agregacao = 'ULTIMA' THEN
            SELECT m.valor, m.medido_em, m.contato_id INTO v_val, v_ev, v_ct
              FROM medicao m
             WHERE m.cidadao_id = p_cid AND m.tipo = c.medicao AND NOT m.invalidada
               AND m.medido_em <= p_ref AND m.medido_em >= v_ini
             ORDER BY m.medido_em DESC, m.id DESC
             LIMIT 1;
            v_txt := 'última';
        ELSIF c.agregacao = 'MEDIA_ULTIMAS' THEN
            SELECT avg(x.valor), max(x.medido_em),
                   (array_agg(x.contato_id ORDER BY x.medido_em DESC))[1], count(*)
              INTO v_val, v_ev, v_ct, v_n
              FROM (SELECT m.valor, m.medido_em, m.contato_id
                      FROM medicao m
                     WHERE m.cidadao_id = p_cid AND m.tipo = c.medicao AND NOT m.invalidada
                       AND m.medido_em <= p_ref AND m.medido_em >= v_ini
                     ORDER BY m.medido_em DESC, m.id DESC
                     LIMIT coalesce(c.n_leituras, 3)) x;
            v_txt := format('média das %s últimas', v_n);
        ELSE -- PIOR: maior valor para limites ">"; menor valor para limites "<"
            SELECT m.valor, m.medido_em, m.contato_id INTO v_val, v_ev, v_ct
              FROM medicao m
             WHERE m.cidadao_id = p_cid AND m.tipo = c.medicao AND NOT m.invalidada
               AND m.medido_em <= p_ref AND m.medido_em >= v_ini
             ORDER BY CASE WHEN c.operador IN ('>','>=') THEN -m.valor ELSE m.valor END, m.medido_em DESC
             LIMIT 1;
            v_txt := format('pior em %sh', c.janela_horas);
        END IF;

        IF v_val IS NOT NULL THEN
            r.valor := round(v_val, 1);
            r.ok := fn_comparar(v_val, c.operador, c.v1, c.v2);
            r.evidencia_em := v_ev;
            r.evidencia_contato := v_ct;
            r.texto := format('%s (%s) = %s [%s]', c.medicao, v_txt, round(v_val, 1), v_lim);
        ELSE
            r.texto := format('%s (%s): sem leitura', c.medicao, v_txt);
        END IF;

    WHEN 'VARIACAO_MEDICAO' THEN
        SELECT m.valor, m.medido_em, m.contato_id INTO v_val, v_ev, v_ct
          FROM medicao m
         WHERE m.cidadao_id = p_cid AND m.tipo = c.medicao AND NOT m.invalidada
           AND m.medido_em <= p_ref AND m.medido_em >= v_ini
         ORDER BY m.medido_em DESC, m.id DESC
         LIMIT 1;
        IF v_val IS NOT NULL THEN
            SELECT CASE WHEN c.direcao = 'QUEDA' THEN max(m.valor) ELSE min(m.valor) END
              INTO v_base
              FROM medicao m
             WHERE m.cidadao_id = p_cid AND m.tipo = c.medicao AND NOT m.invalidada
               AND m.medido_em >= v_ini AND m.medido_em < v_ev;
        END IF;
        IF v_base IS NOT NULL AND v_base <> 0 THEN
            r.valor := CASE WHEN c.direcao = 'QUEDA' THEN v_base - v_val ELSE v_val - v_base END;
            IF c.unidade = 'PCT' THEN
                r.valor := r.valor / v_base * 100;
            END IF;
            r.valor := round(r.valor, 1);
            r.ok := fn_comparar(r.valor, c.operador, c.v1, c.v2);
            r.evidencia_em := v_ev;
            r.evidencia_contato := v_ct;
            r.texto := format('%s de %s = %s%s em %s dias [%s]', lower(c.direcao), c.medicao, r.valor,
                              CASE WHEN c.unidade = 'PCT' THEN '%' ELSE '' END,
                              round(c.janela_horas / 24.0), v_lim);
        ELSE
            r.texto := format('%s: leituras insuficientes para calcular variação', c.medicao);
        END IF;

    WHEN 'IDADE' THEN
        SELECT date_part('year', age(p_ref::date, ci.data_nascimento))::int INTO v_n
          FROM cidadao ci WHERE ci.id = p_cid;
        r.valor := v_n;
        r.ok := fn_comparar(v_n, c.operador, c.v1, c.v2);
        r.texto := format('idade %s anos [%s]', v_n, v_lim);

    WHEN 'EVENTO' THEN
        SELECT count(*), max(e.ocorrido_em) INTO v_n, v_ev
          FROM evento_assistencial e
         WHERE e.cidadao_id = p_cid AND e.tipo = c.evento
           AND e.ocorrido_em <= p_ref AND e.ocorrido_em >= v_ini;
        r.valor := v_n;
        r.ok := fn_comparar(v_n, c.operador, c.v1, c.v2);
        r.evidencia_em := v_ev;
        r.texto := format('%s %s em %s dias [%s]', v_n, lower(c.evento), round(c.janela_horas / 24.0), v_lim);

    WHEN 'ADESAO' THEN
        SELECT a.pct, a.avaliada_em, a.contato_id INTO v_val, v_ev, v_ct
          FROM fn_adesao(p_cid, p_acomp, p_ref) a;
        IF v_val IS NOT NULL THEN
            r.valor := v_val;
            r.ok := fn_comparar(v_val, c.operador, c.v1, c.v2);
            r.evidencia_em := v_ev;
            r.evidencia_contato := v_ct;
            r.texto := format('adesão %s%% [%s]', v_val, v_lim);
        ELSE
            r.texto := 'adesão ainda não avaliada';
        END IF;
    END CASE;

    IF c.negar THEN
        r.ok := NOT r.ok;
        r.evidencia_em := NULL;
        r.evidencia_contato := NULL;
        r.texto := 'NÃO (' || r.texto || ')';
    END IF;
    RETURN r;
END $$;

-- -----------------------------------------------------------------------------
-- Calcula a classificação de um acompanhamento (não grava nada).
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_calcular(p_acomp bigint, p_ref timestamptz DEFAULT fn_agora())
RETURNS t_calculo
LANGUAGE plpgsql STABLE AS $$
DECLARE
    a       acompanhamento;
    res     t_calculo;
    v_vital int := fn_param('PONTOS_ALERTA_VITAL');
    v_crit  jsonb;
    v_gat   jsonb;
BEGIN
    SELECT * INTO a FROM acompanhamento WHERE id = p_acomp;
    IF NOT FOUND THEN
        RETURN NULL;
    END IF;
    SELECT id INTO res.matriz_id FROM matriz WHERE linha_cuidado = a.linha_cuidado AND ativa;
    IF res.matriz_id IS NULL THEN
        RETURN NULL;   -- linha sem matriz (sífilis, hanseníase, HPV)
    END IF;

    -- 1) avalia todas as condições das regras da matriz (critérios e gatilhos)
    WITH cond AS (
        SELECT r.id AS regra_id, r.criterio_id, r.gatilho_id, rc.id AS cond_id, ev.*
          FROM regra r
          JOIN regra_condicao rc ON rc.regra_id = r.id
          CROSS JOIN LATERAL fn_avaliar_condicao(rc, a.cidadao_id, a.id, p_ref) ev
         WHERE r.criterio_id IN (SELECT id FROM criterio WHERE matriz_id = res.matriz_id)
            OR r.gatilho_id  IN (SELECT id FROM gatilho  WHERE matriz_id = res.matriz_id)
    ),
    -- 2) regra atendida = todas as condições verdadeiras ("E")
    regra_ok AS (
        SELECT regra_id, criterio_id, gatilho_id,
               bool_and(ok) AS ok,
               max(evidencia_em) AS evidencia_em,
               (array_agg(evidencia_contato ORDER BY evidencia_em DESC NULLS LAST))[1] AS evidencia_contato,
               string_agg(texto, ' E ' ORDER BY cond_id) AS texto
          FROM cond
         GROUP BY regra_id, criterio_id, gatilho_id
    ),
    -- 3) critério atendido = alguma regra atendida ("OU")
    crit_ok AS (
        SELECT c.id, c.dimensao, c.grupo, c.nivel, c.pontos, c.descricao,
               max(ro.evidencia_em) AS evidencia_em,
               (array_agg(ro.evidencia_contato ORDER BY ro.evidencia_em DESC NULLS LAST))[1] AS evidencia_contato,
               jsonb_agg(ro.texto ORDER BY ro.regra_id) AS motivos
          FROM criterio c
          JOIN regra_ok ro ON ro.criterio_id = c.id AND ro.ok
         GROUP BY c.id
    ),
    -- 4) em cada grupo vale o critério de maior pontuação
    contam AS (
        SELECT DISTINCT ON (dimensao, grupo) id
          FROM crit_ok
         ORDER BY dimensao, grupo, pontos DESC, evidencia_em DESC NULLS LAST, id
    ),
    gat AS (
        SELECT g.id, g.codigo, g.efeito, g.prazo_horas, g.descricao, g.linha_destino,
               max(ro.evidencia_em) AS evidencia_em,
               (array_agg(ro.evidencia_contato ORDER BY ro.evidencia_em DESC NULLS LAST))[1] AS evidencia_contato,
               jsonb_agg(ro.texto ORDER BY ro.regra_id) AS motivos
          FROM gatilho g
          JOIN regra_ok ro ON ro.gatilho_id = g.id AND ro.ok
         GROUP BY g.id
    )
    SELECT
        coalesce((SELECT jsonb_agg(jsonb_build_object(
                    'id', k.id, 'dimensao', k.dimensao, 'grupo', k.grupo, 'nivel', k.nivel,
                    'pontos', k.pontos, 'descricao', k.descricao,
                    'conta', k.id IN (SELECT id FROM contam),
                    'motivos', k.motivos,
                    'evidencia_em', k.evidencia_em, 'evidencia_contato', k.evidencia_contato)
                  ORDER BY k.dimensao, k.pontos DESC, k.id) FROM crit_ok k), '[]'::jsonb),
        coalesce((SELECT jsonb_agg(jsonb_build_object(
                    'id', g.id, 'codigo', g.codigo, 'efeito', g.efeito, 'prazo_horas', g.prazo_horas,
                    'descricao', g.descricao, 'linha_destino', g.linha_destino, 'motivos', g.motivos,
                    'evidencia_em', g.evidencia_em, 'evidencia_contato', g.evidencia_contato)
                  ORDER BY g.id) FROM gat g), '[]'::jsonb)
      INTO v_crit, v_gat;

    -- 5) pontos por dimensão
    SELECT coalesce(sum((e->>'pontos')::int) FILTER (WHERE e->>'dimensao' = 'A'), 0),
           coalesce(sum((e->>'pontos')::int) FILTER (WHERE e->>'dimensao' = 'B'), 0),
           coalesce(sum((e->>'pontos')::int) FILTER (WHERE e->>'dimensao' = 'C'), 0),
           coalesce(sum((e->>'pontos')::int) FILTER (WHERE e->>'dimensao' = 'D'), 0),
           coalesce(sum((e->>'pontos')::int) FILTER (WHERE e->>'dimensao' = 'E'), 0)
      INTO res.pontos_a, res.pontos_b, res.pontos_c, res.pontos_d, res.pontos_e
      FROM jsonb_array_elements(v_crit) e
     WHERE (e->>'conta')::boolean;

    res.escore := res.pontos_a + res.pontos_b + res.pontos_c + res.pontos_d + res.pontos_e;

    SELECT e->>'nivel' INTO res.nivel_criticidade
      FROM jsonb_array_elements(v_crit) e
     WHERE (e->>'conta')::boolean AND e->>'dimensao' = 'A'
     ORDER BY (e->>'pontos')::int DESC LIMIT 1;

    -- evidência do nível crítico (para não repetir alerta com o mesmo dado)
    SELECT (e->>'evidencia_em')::timestamptz, (e->>'evidencia_contato')::bigint
      INTO res.evidencia_vital, res.evidencia_vital_contato
      FROM jsonb_array_elements(v_crit) e
     WHERE e->>'dimensao' = 'A' AND (e->>'pontos')::int >= v_vital
     ORDER BY (e->>'evidencia_em')::timestamptz DESC NULLS LAST LIMIT 1;

    SELECT (e->>'evidencia_contato')::bigint INTO res.evidencia_geral_contato
      FROM jsonb_array_elements(v_crit) e
     WHERE (e->>'conta')::boolean
     ORDER BY (e->>'evidencia_em')::timestamptz DESC NULLS LAST LIMIT 1;

    res.alerta_vital := res.pontos_a >= v_vital;
    res.prioridade_forcada := EXISTS (SELECT 1 FROM jsonb_array_elements(v_gat) g
                                       WHERE g->>'efeito' = 'PRIORIDADE_ALTA');

    SELECT f.prioridade, f.modalidade INTO res.prioridade, res.modalidade
      FROM faixa_prioridade f
     WHERE CASE WHEN res.prioridade_forcada THEN f.prioridade = 'ALTA'
                ELSE res.escore >= f.escore_min AND (f.escore_max IS NULL OR res.escore <= f.escore_max) END;

    SELECT pct INTO res.adesao_pct FROM fn_adesao(a.cidadao_id, a.id, p_ref);

    res.gatilhos := v_gat;
    res.detalhe := jsonb_build_object(
        'criterios',  v_crit,
        'gatilhos',   v_gat,
        'adesao_pct', res.adesao_pct,
        'assinatura', md5(concat_ws('|', res.pontos_a, res.pontos_b, res.pontos_c, res.pontos_d,
                          res.pontos_e, res.escore, res.prioridade, res.prioridade_forcada, res.alerta_vital,
                          (SELECT string_agg(e->>'id', ',' ORDER BY (e->>'id')::int) FROM jsonb_array_elements(v_crit) e),
                          (SELECT string_agg(g->>'id', ',' ORDER BY (g->>'id')::int) FROM jsonb_array_elements(v_gat) g))));
    RETURN res;
END $$;

-- -----------------------------------------------------------------------------
-- Abre (ou atualiza) um alerta, sem duplicar.
--   * No máximo um alerta pendente (ABERTO/CONTATADO) por tipo/gatilho.
--   * Um mesmo dado (evidência) nunca gera dois alertas.
--   * Dado coletado durante contato síncrono bem-sucedido: o alerta já nasce
--     CONTATADO (o profissional estava com o cidadão), mas vai à supervisão.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_abrir_alerta(
    p_acomp bigint, p_tipo text, p_gatilho int, p_descricao text, p_prazo_horas int,
    p_evid timestamptz, p_evid_contato bigint, p_ja_ativo boolean, p_ref timestamptz,
    p_exige_contato boolean DEFAULT true)
RETURNS bigint
LANGUAGE plpgsql AS $$
DECLARE
    pend    alerta;
    v_sinc  contato;
    v_ult   timestamptz;
    v_n     int;
    v_id    bigint;
BEGIN
    IF p_evid_contato IS NOT NULL THEN
        SELECT * INTO v_sinc FROM contato
         WHERE id = p_evid_contato AND modalidade = 'SINCRONO' AND sucesso;
    END IF;

    SELECT * INTO pend FROM alerta
     WHERE acompanhamento_id = p_acomp AND tipo = p_tipo AND gatilho_chave = coalesce(p_gatilho, 0)
       AND status IN ('ABERTO','CONTATADO');

    IF pend.id IS NOT NULL THEN
        IF p_evid IS NOT NULL AND (pend.evidencia_ate IS NULL OR p_evid > pend.evidencia_ate) THEN
            IF pend.status = 'CONTATADO' AND v_sinc.id IS NULL AND p_exige_contato THEN
                -- dado novo chegou depois do contato, fora de contato síncrono: novo alerta
                UPDATE alerta SET status = 'RESOLVIDO', resolvido_em = p_ref,
                       conduta = coalesce(conduta, 'Substituído por alerta com dado mais recente')
                 WHERE id = pend.id;
            ELSE
                UPDATE alerta SET evidencia_ate = p_evid WHERE id = pend.id;
                RETURN pend.id;
            END IF;
        ELSE
            RETURN pend.id;
        END IF;
    ELSE
        SELECT max(evidencia_ate), count(*) INTO v_ult, v_n
          FROM alerta
         WHERE acompanhamento_id = p_acomp AND tipo = p_tipo AND gatilho_chave = coalesce(p_gatilho, 0);
        IF v_n > 0 THEN
            IF p_evid IS NULL THEN
                IF p_ja_ativo THEN RETURN NULL; END IF;        -- sem dado novo: só na transição
            ELSIF v_ult IS NOT NULL AND p_evid <= v_ult THEN
                RETURN NULL;                                   -- mesmo dado já gerou alerta
            END IF;
        END IF;
    END IF;

    INSERT INTO alerta (acompanhamento_id, tipo, gatilho_id, descricao, exige_contato, criado_em,
                        prazo_em, evidencia_ate, status, contatado_em, contato_id, resolvido_em, conduta)
    VALUES (p_acomp, p_tipo, p_gatilho, p_descricao, p_exige_contato, p_ref,
            CASE WHEN p_prazo_horas IS NOT NULL THEN p_ref + make_interval(hours => p_prazo_horas) END,
            p_evid,
            CASE WHEN v_sinc.id IS NULL OR NOT p_exige_contato THEN 'ABERTO'
                 WHEN p_tipo = 'ESCORE_ALTO' THEN 'RESOLVIDO'
                 ELSE 'CONTATADO' END,
            CASE WHEN p_exige_contato THEN v_sinc.realizado_em END,
            CASE WHEN p_exige_contato THEN v_sinc.id END,
            CASE WHEN p_exige_contato AND v_sinc.id IS NOT NULL AND p_tipo = 'ESCORE_ALTO' THEN v_sinc.realizado_em END,
            CASE WHEN p_exige_contato AND v_sinc.id IS NOT NULL AND p_tipo = 'ESCORE_ALTO'
                 THEN 'Identificado durante contato síncrono' END)
    ON CONFLICT DO NOTHING
    RETURNING id INTO v_id;
    RETURN v_id;
END $$;

-- -----------------------------------------------------------------------------
-- Gera / encerra alertas a partir de uma classificação.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_processar_alertas(a acompanhamento, r t_calculo, ant classificacao, p_ref timestamptz)
RETURNS void
LANGUAGE plpgsql AS $$
DECLARE
    g       jsonb;
    v_ja    boolean;
BEGIN
    -- 1) Criticidade vital (A = 6): contato em até 24 h, qualquer escore
    IF r.alerta_vital THEN
        PERFORM fn_abrir_alerta(a.id, 'CRITICIDADE_VITAL', NULL,
            format('Criticidade %s (A = %s): contato síncrono em até %s h; navegação imediata se risco de vida',
                   r.nivel_criticidade, r.pontos_a, fn_param('PRAZO_ALERTA_VITAL_HORAS')),
            fn_param('PRAZO_ALERTA_VITAL_HORAS')::int, r.evidencia_vital, r.evidencia_vital_contato,
            coalesce(ant.alerta_vital, false), p_ref);
    ELSE
        UPDATE alerta SET status = 'RESOLVIDO', resolvido_em = p_ref,
               conduta = coalesce(conduta, 'Criticidade normalizada após o contato')
         WHERE acompanhamento_id = a.id AND tipo = 'CRITICIDADE_VITAL' AND status = 'CONTATADO';
    END IF;

    -- 2) Escore > 10 (ou prioridade alta forçada) sem alerta vital: contato em até 72 h
    IF r.prioridade = 'ALTA' AND NOT r.alerta_vital
       AND (ant.id IS NULL OR ant.prioridade <> 'ALTA') THEN
        PERFORM fn_abrir_alerta(a.id, 'ESCORE_ALTO', NULL,
            CASE WHEN r.prioridade_forcada
                 THEN 'Prioridade ALTA automática por gatilho da linha de cuidado: contato em até '
                      || fn_param('PRAZO_ESCORE_ALTO_HORAS') || ' h'
                 ELSE format('Escore %s (> 10): contato síncrono prioritário em até %s h',
                             r.escore, fn_param('PRAZO_ESCORE_ALTO_HORAS')) END,
            fn_param('PRAZO_ESCORE_ALTO_HORAS')::int, NULL, r.evidencia_geral_contato, false, p_ref);
    ELSIF r.prioridade <> 'ALTA' THEN
        UPDATE alerta SET status = 'CANCELADO', resolvido_em = p_ref,
               conduta = 'Prioridade deixou de ser ALTA antes do contato'
         WHERE acompanhamento_id = a.id AND tipo = 'ESCORE_ALTO' AND status = 'ABERTO';
    END IF;

    -- 3) Gatilhos da linha de cuidado (sem pontos).
    --    Só ALERTA_24H entra na fila do operador com precedência (item 6.6);
    --    NAVEGACAO_APS e ROTEAMENTO são tarefas da supervisão/navegação (9.2),
    --    com prazo, encerradas por quem executa a navegação.
    FOR g IN SELECT * FROM jsonb_array_elements(r.gatilhos) LOOP
        CONTINUE WHEN g->>'efeito' = 'PRIORIDADE_ALTA';   -- já tratado no item 2
        v_ja := ant.id IS NOT NULL
                AND ant.detalhe->'gatilhos' @> jsonb_build_array(jsonb_build_object('id', (g->>'id')::int));
        PERFORM fn_abrir_alerta(a.id, 'GATILHO', (g->>'id')::int,
            g->>'descricao' || CASE WHEN g->>'efeito' = 'ROTEAMENTO'
                                    THEN ' → avaliar inclusão na linha ' || (g->>'linha_destino') ELSE '' END,
            coalesce((g->>'prazo_horas')::int, fn_param('PRAZO_ALERTA_VITAL_HORAS')::int),
            (g->>'evidencia_em')::timestamptz, (g->>'evidencia_contato')::bigint,
            v_ja, p_ref, g->>'efeito' = 'ALERTA_24H');
    END LOOP;

    -- gatilhos que deixaram de valer depois do contato: resolvidos
    UPDATE alerta al SET status = 'RESOLVIDO', resolvido_em = p_ref,
           conduta = coalesce(conduta, 'Condição normalizada após o contato')
     WHERE al.acompanhamento_id = a.id AND al.tipo = 'GATILHO' AND al.status = 'CONTATADO'
       AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(r.gatilhos) x
                        WHERE (x->>'id')::int = al.gatilho_id);
END $$;

-- -----------------------------------------------------------------------------
-- Reclassifica um acompanhamento: calcula, grava histórico se mudou, gera alertas.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_reclassificar(p_acomp bigint, p_motivo text DEFAULT 'recálculo manual',
                                            p_ref timestamptz DEFAULT fn_agora())
RETURNS bigint
LANGUAGE plpgsql AS $$
DECLARE
    a       acompanhamento;
    r       t_calculo;
    ant     classificacao;
    v_id    bigint;
BEGIN
    SELECT * INTO a FROM acompanhamento WHERE id = p_acomp FOR UPDATE;
    IF NOT FOUND OR a.status <> 'ATIVO' THEN
        RETURN NULL;
    END IF;

    r := fn_calcular(p_acomp, p_ref);
    IF r.matriz_id IS NULL THEN
        RETURN NULL;
    END IF;

    SELECT * INTO ant FROM classificacao WHERE id = a.classificacao_atual_id;

    IF ant.id IS NULL OR ant.detalhe->>'assinatura' IS DISTINCT FROM r.detalhe->>'assinatura' THEN
        INSERT INTO classificacao (acompanhamento_id, matriz_id, calculada_em, motivo,
                                   pontos_a, pontos_b, pontos_c, pontos_d, pontos_e, escore,
                                   nivel_criticidade, prioridade, prioridade_forcada, alerta_vital,
                                   modalidade, adesao_pct, detalhe)
        VALUES (p_acomp, r.matriz_id, p_ref, p_motivo,
                r.pontos_a, r.pontos_b, r.pontos_c, r.pontos_d, r.pontos_e, r.escore,
                r.nivel_criticidade, r.prioridade, r.prioridade_forcada, r.alerta_vital,
                r.modalidade, r.adesao_pct, r.detalhe)
        RETURNING id INTO v_id;
        UPDATE acompanhamento SET classificacao_atual_id = v_id WHERE id = p_acomp;
    ELSE
        v_id := ant.id;
    END IF;

    PERFORM fn_processar_alertas(a, r, ant, p_ref);
    RETURN v_id;
END $$;

CREATE OR REPLACE FUNCTION fn_reclassificar_cidadao(p_cid bigint, p_motivo text,
                                                    p_ref timestamptz DEFAULT fn_agora())
RETURNS int
LANGUAGE plpgsql AS $$
DECLARE
    v_id bigint;
    n    int := 0;
BEGIN
    FOR v_id IN
        SELECT a.id FROM acompanhamento a
          JOIN linha_cuidado l ON l.codigo = a.linha_cuidado
         WHERE a.cidadao_id = p_cid AND a.status = 'ATIVO' AND l.possui_matriz
         ORDER BY a.id
    LOOP
        PERFORM fn_reclassificar(v_id, p_motivo, p_ref);
        n := n + 1;
    END LOOP;
    RETURN n;
END $$;

-- Rotina diária: janelas de tempo vencem sozinhas (pior medição em 72 h,
-- urgências em 6 meses, validade de sintomas, aniversário). Agendar, ex.:
--   SELECT cron.schedule('telemon-diario', '0 6 * * *', 'SELECT telemon.fn_reclassificar_todos()');
CREATE OR REPLACE FUNCTION fn_reclassificar_todos(p_ref timestamptz DEFAULT fn_agora())
RETURNS int
LANGUAGE plpgsql AS $$
DECLARE
    v_id bigint;
    n    int := 0;
BEGIN
    FOR v_id IN
        SELECT a.id FROM acompanhamento a
          JOIN linha_cuidado l ON l.codigo = a.linha_cuidado
         WHERE a.status = 'ATIVO' AND l.possui_matriz
    LOOP
        PERFORM fn_reclassificar(v_id, 'rotina diária', p_ref);
        n := n + 1;
    END LOOP;
    RETURN n;
END $$;

-- -----------------------------------------------------------------------------
-- GATILHOS DE BANCO: reclassificação automática
-- -----------------------------------------------------------------------------

-- Qualquer dado novo/alterado/excluído de um cidadão recalcula seus acompanhamentos.
-- (Gatilhos por comando: uma importação de 10 mil medições recalcula cada cidadão uma vez.)
CREATE OR REPLACE FUNCTION trg_reclassificar_novos() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE v_cid bigint;
BEGIN
    FOR v_cid IN SELECT DISTINCT cidadao_id FROM novos LOOP
        PERFORM fn_reclassificar_cidadao(v_cid, TG_TABLE_NAME || ' (' || lower(TG_OP) || ')');
    END LOOP;
    RETURN NULL;
END $$;

CREATE OR REPLACE FUNCTION trg_reclassificar_antigos() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE v_cid bigint;
BEGIN
    FOR v_cid IN SELECT DISTINCT cidadao_id FROM antigos LOOP
        PERFORM fn_reclassificar_cidadao(v_cid, TG_TABLE_NAME || ' (' || lower(TG_OP) || ')');
    END LOOP;
    RETURN NULL;
END $$;

DO $$
DECLARE t text;
BEGIN
    FOREACH t IN ARRAY ARRAY['medicao','achado','problema_condicao','evento_assistencial','orientacao'] LOOP
        EXECUTE format('CREATE TRIGGER %1$s_reclass_ins AFTER INSERT ON %1$s REFERENCING NEW TABLE AS novos
                        FOR EACH STATEMENT EXECUTE FUNCTION trg_reclassificar_novos()', t);
        EXECUTE format('CREATE TRIGGER %1$s_reclass_upd AFTER UPDATE ON %1$s REFERENCING NEW TABLE AS novos
                        FOR EACH STATEMENT EXECUTE FUNCTION trg_reclassificar_novos()', t);
        EXECUTE format('CREATE TRIGGER %1$s_reclass_del AFTER DELETE ON %1$s REFERENCING OLD TABLE AS antigos
                        FOR EACH STATEMENT EXECUTE FUNCTION trg_reclassificar_antigos()', t);
    END LOOP;
END $$;

-- Medição: barra valores implausíveis e datas no futuro.
CREATE OR REPLACE FUNCTION trg_medicao_validar() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE t tipo_medicao;
BEGIN
    SELECT * INTO t FROM tipo_medicao WHERE codigo = NEW.tipo;
    IF NEW.valor < t.minimo_plausivel OR NEW.valor > t.maximo_plausivel THEN
        RAISE EXCEPTION 'Medição % = % fora da faixa plausível (% a % %)',
            NEW.tipo, NEW.valor, t.minimo_plausivel, t.maximo_plausivel, t.unidade;
    END IF;
    IF NEW.medido_em > now() + interval '10 minutes' THEN
        RAISE EXCEPTION 'Medição com data no futuro (%)', NEW.medido_em;
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER medicao_validar BEFORE INSERT OR UPDATE ON medicao
    FOR EACH ROW EXECUTE FUNCTION trg_medicao_validar();

-- Acompanhamento: bloqueia inclusão após recusa/óbito; classifica ao incluir;
-- cancela alertas ao encerrar.
CREATE OR REPLACE FUNCTION trg_acompanhamento_antes() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'INSERT' AND EXISTS (SELECT 1 FROM cidadao
                                     WHERE id = NEW.cidadao_id
                                       AND (recusa_tcle_em IS NOT NULL OR obito_em IS NOT NULL)) THEN
        RAISE EXCEPTION 'Cidadão % tem recusa de TCLE ou óbito registrado: inclusão bloqueada (protocolo 5.5)',
            NEW.cidadao_id;
    END IF;
    IF NEW.status = 'ENCERRADO' AND NEW.encerrado_em IS NULL THEN
        NEW.encerrado_em := fn_agora();
    END IF;
    RETURN NEW;
END $$;
CREATE TRIGGER acompanhamento_antes BEFORE INSERT OR UPDATE ON acompanhamento
    FOR EACH ROW EXECUTE FUNCTION trg_acompanhamento_antes();

CREATE OR REPLACE FUNCTION trg_acompanhamento_incluido() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    PERFORM fn_reclassificar(NEW.id, 'inclusão no telemonitoramento');
    RETURN NULL;
END $$;
CREATE TRIGGER acompanhamento_incluido AFTER INSERT ON acompanhamento
    FOR EACH ROW EXECUTE FUNCTION trg_acompanhamento_incluido();

CREATE OR REPLACE FUNCTION trg_acompanhamento_encerrado() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    UPDATE alerta SET status = 'CANCELADO', resolvido_em = NEW.encerrado_em,
           conduta = coalesce(conduta, 'Acompanhamento encerrado: ' || NEW.desfecho)
     WHERE acompanhamento_id = NEW.id AND status IN ('ABERTO','CONTATADO');
    IF NEW.desfecho = 'RECUSA' THEN
        UPDATE cidadao SET recusa_tcle_em = coalesce(recusa_tcle_em, NEW.encerrado_em) WHERE id = NEW.cidadao_id;
    ELSIF NEW.desfecho = 'OBITO' THEN
        UPDATE cidadao SET obito_em = coalesce(obito_em, NEW.encerrado_em::date) WHERE id = NEW.cidadao_id;
    END IF;
    RETURN NULL;
END $$;
CREATE TRIGGER acompanhamento_encerrado AFTER UPDATE OF status ON acompanhamento
    FOR EACH ROW WHEN (OLD.status = 'ATIVO' AND NEW.status = 'ENCERRADO')
    EXECUTE FUNCTION trg_acompanhamento_encerrado();

-- Cidadão: mudança de data de nascimento muda a idade (dimensão E).
CREATE OR REPLACE FUNCTION trg_cidadao_nascimento() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
    PERFORM fn_reclassificar_cidadao(NEW.id, 'data de nascimento alterada');
    RETURN NULL;
END $$;
CREATE TRIGGER cidadao_nascimento AFTER UPDATE OF data_nascimento ON cidadao
    FOR EACH ROW WHEN (OLD.data_nascimento IS DISTINCT FROM NEW.data_nascimento)
    EXECUTE FUNCTION trg_cidadao_nascimento();

-- Contato: cumpre prazos de alertas e detecta perda de seguimento.
CREATE OR REPLACE FUNCTION trg_contato_registrado() RETURNS trigger
LANGUAGE plpgsql AS $$
DECLARE
    v_acomp     bigint;
    v_sucesso   timestamptz;
    v_falhas    int;
BEGIN
    IF NEW.sucesso THEN
        -- contato restabelecido encerra a pendência de perda de seguimento
        UPDATE alerta al SET status = 'RESOLVIDO', resolvido_em = NEW.realizado_em,
               contatado_em = NEW.realizado_em, contato_id = NEW.id, conduta = 'Contato restabelecido'
          FROM acompanhamento ac
         WHERE al.acompanhamento_id = ac.id AND ac.cidadao_id = NEW.cidadao_id
           AND (NEW.acompanhamento_id IS NULL OR ac.id = NEW.acompanhamento_id)
           AND al.tipo = 'PERDA_SEGUIMENTO' AND al.status IN ('ABERTO','CONTATADO');

        IF NEW.modalidade = 'SINCRONO' THEN
            -- prazo cumprido: escore alto se resolve com o contato; os demais vão à supervisão
            UPDATE alerta al
               SET status       = CASE WHEN al.tipo = 'ESCORE_ALTO' THEN 'RESOLVIDO' ELSE 'CONTATADO' END,
                   contatado_em = NEW.realizado_em,
                   contato_id   = NEW.id,
                   resolvido_em = CASE WHEN al.tipo = 'ESCORE_ALTO' THEN NEW.realizado_em END,
                   conduta      = CASE WHEN al.tipo = 'ESCORE_ALTO' THEN 'Contato síncrono realizado' END
              FROM acompanhamento ac
             WHERE al.acompanhamento_id = ac.id AND ac.cidadao_id = NEW.cidadao_id
               AND (NEW.acompanhamento_id IS NULL OR ac.id = NEW.acompanhamento_id)
               AND al.status = 'ABERTO' AND al.exige_contato;
        END IF;
    ELSE
        FOR v_acomp IN
            SELECT id FROM acompanhamento
             WHERE cidadao_id = NEW.cidadao_id AND status = 'ATIVO'
               AND (NEW.acompanhamento_id IS NULL OR id = NEW.acompanhamento_id)
        LOOP
            SELECT max(realizado_em) INTO v_sucesso FROM contato
             WHERE cidadao_id = NEW.cidadao_id AND sucesso
               AND (acompanhamento_id IS NULL OR acompanhamento_id = v_acomp);
            SELECT count(*) INTO v_falhas FROM contato
             WHERE cidadao_id = NEW.cidadao_id AND NOT sucesso
               AND (acompanhamento_id IS NULL OR acompanhamento_id = v_acomp)
               AND realizado_em > coalesce(v_sucesso, '-infinity');
            IF v_falhas >= fn_param('TENTATIVAS_PERDA_SEGUIMENTO') THEN
                PERFORM fn_abrir_alerta(v_acomp, 'PERDA_SEGUIMENTO', NULL,
                    format('%s tentativas de contato sem sucesso: avaliar perda de seguimento e acionar busca ativa (UBS/ACS)', v_falhas),
                    fn_param('PRAZO_PERDA_SEGUIMENTO_HORAS')::int, NEW.realizado_em, NULL, true,
                    greatest(NEW.realizado_em, fn_agora()), false);
            END IF;
        END LOOP;
    END IF;
    RETURN NULL;
END $$;
CREATE TRIGGER contato_registrado AFTER INSERT ON contato
    FOR EACH ROW EXECUTE FUNCTION trg_contato_registrado();

-- -----------------------------------------------------------------------------
-- FUNÇÕES DE CONFIGURAÇÃO (para cadastrar/alterar matrizes de forma legível)
-- -----------------------------------------------------------------------------
-- Condições (cada uma devolve um jsonb que cfg_regra grava em regra_condicao)
CREATE OR REPLACE FUNCTION c_sempre() RETURNS jsonb LANGUAGE sql IMMUTABLE AS
$$ SELECT '{"tipo":"SEMPRE"}'::jsonb $$;

CREATE OR REPLACE FUNCTION c_fator(p_fator text) RETURNS jsonb LANGUAGE sql IMMUTABLE AS
$$ SELECT jsonb_build_object('tipo','FATOR','fator',p_fator) $$;

CREATE OR REPLACE FUNCTION c_grupo(p_grupo text) RETURNS jsonb LANGUAGE sql IMMUTABLE AS
$$ SELECT jsonb_build_object('tipo','FATOR','grupo_fator',p_grupo) $$;

CREATE OR REPLACE FUNCTION c_sem_fator(p_fator text) RETURNS jsonb LANGUAGE sql IMMUTABLE AS
$$ SELECT jsonb_build_object('tipo','FATOR','fator',p_fator,'negar',true) $$;

CREATE OR REPLACE FUNCTION c_contagem(p_grupo text, p_op text, p_v1 numeric) RETURNS jsonb LANGUAGE sql IMMUTABLE AS
$$ SELECT jsonb_build_object('tipo','CONTAGEM_FATORES','grupo_fator',p_grupo,'operador',p_op,'v1',p_v1) $$;

CREATE OR REPLACE FUNCTION c_media(p_med text, p_op text, p_v1 numeric, p_v2 numeric DEFAULT NULL,
                                   p_n int DEFAULT 3, p_janela_h int DEFAULT NULL) RETURNS jsonb
LANGUAGE sql IMMUTABLE AS
$$ SELECT jsonb_build_object('tipo','MEDICAO','medicao',p_med,'agregacao','MEDIA_ULTIMAS','n_leituras',p_n,
                             'janela_horas',p_janela_h,'operador',p_op,'v1',p_v1,'v2',p_v2) $$;

CREATE OR REPLACE FUNCTION c_ultima(p_med text, p_op text, p_v1 numeric, p_v2 numeric DEFAULT NULL,
                                    p_janela_h int DEFAULT NULL) RETURNS jsonb
LANGUAGE sql IMMUTABLE AS
$$ SELECT jsonb_build_object('tipo','MEDICAO','medicao',p_med,'agregacao','ULTIMA',
                             'janela_horas',p_janela_h,'operador',p_op,'v1',p_v1,'v2',p_v2) $$;

CREATE OR REPLACE FUNCTION c_pior(p_med text, p_op text, p_v1 numeric, p_janela_h int) RETURNS jsonb
LANGUAGE sql IMMUTABLE AS
$$ SELECT jsonb_build_object('tipo','MEDICAO','medicao',p_med,'agregacao','PIOR',
                             'janela_horas',p_janela_h,'operador',p_op,'v1',p_v1) $$;

CREATE OR REPLACE FUNCTION c_variacao(p_med text, p_direcao text, p_unidade text, p_op text, p_v1 numeric,
                                      p_v2 numeric, p_janela_h int) RETURNS jsonb
LANGUAGE sql IMMUTABLE AS
$$ SELECT jsonb_build_object('tipo','VARIACAO_MEDICAO','medicao',p_med,'direcao',p_direcao,'unidade',p_unidade,
                             'operador',p_op,'v1',p_v1,'v2',p_v2,'janela_horas',p_janela_h) $$;

CREATE OR REPLACE FUNCTION c_idade(p_op text, p_v1 numeric, p_v2 numeric DEFAULT NULL) RETURNS jsonb
LANGUAGE sql IMMUTABLE AS
$$ SELECT jsonb_build_object('tipo','IDADE','operador',p_op,'v1',p_v1,'v2',p_v2) $$;

CREATE OR REPLACE FUNCTION c_evento(p_evento text, p_op text, p_v1 numeric, p_janela_h int) RETURNS jsonb
LANGUAGE sql IMMUTABLE AS
$$ SELECT jsonb_build_object('tipo','EVENTO','evento',p_evento,'operador',p_op,'v1',p_v1,'janela_horas',p_janela_h) $$;

CREATE OR REPLACE FUNCTION c_adesao(p_op text, p_v1 numeric, p_v2 numeric DEFAULT NULL) RETURNS jsonb
LANGUAGE sql IMMUTABLE AS
$$ SELECT jsonb_build_object('tipo','ADESAO','operador',p_op,'v1',p_v1,'v2',p_v2) $$;

-- Cadastros
CREATE OR REPLACE FUNCTION cfg_fator(p_codigo text, p_nome text, p_tipo text, p_validade_dias int DEFAULT NULL,
                                     p_grupos text[] DEFAULT '{}', p_cid text[] DEFAULT '{}',
                                     p_ciap text[] DEFAULT '{}', p_fonte text DEFAULT NULL)
RETURNS void LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO fator (codigo, nome, tipo, validade_dias, fonte)
    VALUES (p_codigo, p_nome, p_tipo, p_validade_dias, p_fonte)
    ON CONFLICT (codigo) DO UPDATE
       SET nome = EXCLUDED.nome, tipo = EXCLUDED.tipo, validade_dias = EXCLUDED.validade_dias,
           fonte = coalesce(EXCLUDED.fonte, fator.fonte);
    INSERT INTO grupo_fator (grupo, fator) SELECT unnest(p_grupos), p_codigo ON CONFLICT DO NOTHING;
    INSERT INTO fator_codigo_clinico (sistema, prefixo, fator)
         SELECT 'CID10', fn_normaliza_codigo(x), p_codigo FROM unnest(p_cid) x ON CONFLICT DO NOTHING;
    INSERT INTO fator_codigo_clinico (sistema, prefixo, fator)
         SELECT 'CIAP2', fn_normaliza_codigo(x), p_codigo FROM unnest(p_ciap) x ON CONFLICT DO NOTHING;
END $$;

CREATE OR REPLACE FUNCTION cfg_matriz_ativa(p_linha text) RETURNS int LANGUAGE plpgsql STABLE AS $$
DECLARE v int;
BEGIN
    SELECT id INTO v FROM matriz WHERE linha_cuidado = p_linha AND ativa;
    IF v IS NULL THEN RAISE EXCEPTION 'Linha % sem matriz ativa', p_linha; END IF;
    RETURN v;
END $$;

-- grupo NULL -> o próprio código da dimensão (A..D: vale o maior).
-- Na dimensão E informe um grupo por fator (os grupos se somam).
CREATE OR REPLACE FUNCTION cfg_criterio(p_linha text, p_dim char, p_nivel text, p_pontos int,
                                        p_descricao text, p_grupo text DEFAULT NULL)
RETURNS int LANGUAGE sql AS $$
    INSERT INTO criterio (matriz_id, dimensao, grupo, nivel, pontos, descricao)
    VALUES (cfg_matriz_ativa(p_linha), p_dim, coalesce(p_grupo, p_dim), p_nivel, p_pontos, p_descricao)
    RETURNING id
$$;

CREATE OR REPLACE FUNCTION cfg_gatilho(p_linha text, p_codigo text, p_descricao text, p_efeito text,
                                       p_prazo_horas int DEFAULT NULL, p_destino text DEFAULT NULL)
RETURNS int LANGUAGE sql AS $$
    INSERT INTO gatilho (matriz_id, codigo, descricao, efeito, prazo_horas, linha_destino)
    VALUES (cfg_matriz_ativa(p_linha), p_codigo, p_descricao, p_efeito, p_prazo_horas, p_destino)
    RETURNING id
$$;

CREATE OR REPLACE FUNCTION cfg_regra_condicoes(p_regra int, p_conds jsonb[]) RETURNS void
LANGUAGE plpgsql AS $$
DECLARE c jsonb;
BEGIN
    IF coalesce(array_length(p_conds, 1), 0) = 0 THEN
        RAISE EXCEPTION 'Regra % sem condições (use c_sempre() para regra sempre verdadeira)', p_regra;
    END IF;
    FOREACH c IN ARRAY p_conds LOOP
        INSERT INTO regra_condicao (regra_id, tipo, fator, grupo_fator, medicao, agregacao, n_leituras,
                                    janela_horas, evento, direcao, unidade, operador, v1, v2, negar)
        VALUES (p_regra, c->>'tipo', c->>'fator', c->>'grupo_fator', c->>'medicao', c->>'agregacao',
                (c->>'n_leituras')::int, (c->>'janela_horas')::int, c->>'evento', c->>'direcao',
                c->>'unidade', c->>'operador', (c->>'v1')::numeric, (c->>'v2')::numeric,
                coalesce((c->>'negar')::boolean, false));
    END LOOP;
END $$;

-- Uma regra = condições ligadas por "E". Chame de novo para criar outra regra ("OU").
CREATE OR REPLACE FUNCTION cfg_regra(p_criterio int, VARIADIC p_conds jsonb[]) RETURNS int
LANGUAGE plpgsql AS $$
DECLARE v int;
BEGIN
    INSERT INTO regra (criterio_id) VALUES (p_criterio) RETURNING id INTO v;
    PERFORM cfg_regra_condicoes(v, p_conds);
    RETURN v;
END $$;

CREATE OR REPLACE FUNCTION cfg_regra_gatilho(p_gatilho int, VARIADIC p_conds jsonb[]) RETURNS int
LANGUAGE plpgsql AS $$
DECLARE v int;
BEGIN
    INSERT INTO regra (gatilho_id) VALUES (p_gatilho) RETURNING id INTO v;
    PERFORM cfg_regra_condicoes(v, p_conds);
    RETURN v;
END $$;
