-- =============================================================================
-- Motor de priorização do Telemonitoramento na APS
-- 03 · Situação, agenda, fila diária do operador e painéis
--
--   fn_situacao(ref)          próximo contato de cada acompanhamento ativo
--   fn_fila_do_dia(cap, ref)  fila do operador (item 6.6): alertas primeiro,
--                             depois 30/30/25/10/5 % da capacidade restante
--   vw_situacao               fn_situacao no momento atual
--   vw_envios_assincronos     questionários de automonitoramento a disparar
--   vw_alertas_pendentes      painel da supervisão
--   vw_indicador_prazo        indicador 5 do protocolo (contato no prazo)
-- =============================================================================

SET search_path = telemon, public;

-- -----------------------------------------------------------------------------
-- Situação de cada acompanhamento ativo.
--
-- Categoria (uma por acompanhamento, na ordem):
--   ALERTA          alerta aberto que exige contato (24 h / 72 h)
--   TENTATIVA       a última tentativa síncrona falhou: tentar de novo
--   NOVO            nunca houve contato síncrono (1º contato é sempre síncrono)
--   RECLASSIFICADO  prioridade piorou desde o último contato síncrono
--   REAVALIACAO     prioridade BAIXA: reavaliação síncrona trimestral
--   ACOMPANHAMENTO  MODERADA/ALTA: contato síncrono na cadência pactuada
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_situacao(p_ref timestamptz DEFAULT fn_agora())
RETURNS TABLE (
    acompanhamento_id       bigint,
    cidadao_id              bigint,
    cidadao                 text,
    linha_cuidado           text,
    prioridade              text,
    escore                  int,
    pontos                  text,
    alerta_vital            boolean,
    modalidade              text,
    ultimo_sincrono         timestamptz,
    ultimo_assincrono       timestamptz,
    falhas_seguidas         int,
    alerta                  text,
    prazo_alerta            timestamptz,
    categoria               text,
    devido_sincrono         timestamptz,
    devido_assincrono       timestamptz
)
LANGUAGE sql STABLE AS $$
WITH base AS (
    SELECT a.id, a.cidadao_id, ci.nome, a.linha_cuidado, a.incluido_em,
           a.intervalo_pactuado_dias, a.questionarios_por_mes,
           cl.prioridade, cl.escore, cl.alerta_vital, cl.calculada_em,
           format('A%s B%s C%s D%s E%s', cl.pontos_a, cl.pontos_b, cl.pontos_c, cl.pontos_d, cl.pontos_e) AS pontos,
           f.ordem, f.modalidade AS modalidade_faixa, f.intervalo_padrao_dias, f.reavaliacao_sincrona_dias,
           ult.sinc, ult.assinc, ult.sucesso, ult.falha_sinc
      FROM acompanhamento a
      JOIN cidadao ci ON ci.id = a.cidadao_id
      LEFT JOIN classificacao cl ON cl.id = a.classificacao_atual_id
      LEFT JOIN faixa_prioridade f ON f.prioridade = cl.prioridade
      CROSS JOIN LATERAL (
          SELECT max(ct.realizado_em) FILTER (WHERE ct.sucesso AND ct.modalidade = 'SINCRONO')   AS sinc,
                 max(ct.realizado_em) FILTER (WHERE ct.sucesso AND ct.modalidade = 'ASSINCRONO') AS assinc,
                 max(ct.realizado_em) FILTER (WHERE ct.sucesso)                                  AS sucesso,
                 max(ct.realizado_em) FILTER (WHERE NOT ct.sucesso AND ct.modalidade = 'SINCRONO') AS falha_sinc
            FROM contato ct
           WHERE ct.cidadao_id = a.cidadao_id
             AND (ct.acompanhamento_id IS NULL OR ct.acompanhamento_id = a.id)
             AND ct.realizado_em <= p_ref
      ) ult
     WHERE a.status = 'ATIVO'
),
calc AS (
    SELECT b.*,
           (SELECT count(*) FROM contato ct
             WHERE ct.cidadao_id = b.cidadao_id AND NOT ct.sucesso
               AND (ct.acompanhamento_id IS NULL OR ct.acompanhamento_id = b.id)
               AND ct.realizado_em > coalesce(b.sucesso, '-infinity') AND ct.realizado_em <= p_ref)::int AS falhas,
           al.descricao AS alerta_desc, al.prazo_em AS alerta_prazo,
           -- prioridade vigente no último contato síncrono
           (SELECT f2.ordem FROM classificacao c2
              JOIN faixa_prioridade f2 ON f2.prioridade = c2.prioridade
             WHERE c2.acompanhamento_id = b.id AND c2.calculada_em <= b.sinc
             ORDER BY c2.calculada_em DESC, c2.id DESC LIMIT 1) AS ordem_no_contato
      FROM base b
      LEFT JOIN LATERAL (
          SELECT x.descricao, x.prazo_em FROM alerta x
           WHERE x.acompanhamento_id = b.id AND x.status = 'ABERTO' AND x.exige_contato
           ORDER BY x.prazo_em NULLS LAST LIMIT 1
      ) al ON true
),
cat AS (
    SELECT c.*,
           CASE
               WHEN c.alerta_desc IS NOT NULL                                    THEN 'ALERTA'
               WHEN c.falha_sinc IS NOT NULL AND c.falha_sinc > coalesce(c.sinc, '-infinity') THEN 'TENTATIVA'
               WHEN c.sinc IS NULL                                               THEN 'NOVO'
               WHEN c.ordem > coalesce(c.ordem_no_contato, c.ordem)              THEN 'RECLASSIFICADO'
               WHEN c.prioridade = 'BAIXA'                                       THEN 'REAVALIACAO'
               ELSE 'ACOMPANHAMENTO'
           END AS categoria
      FROM calc c
)
SELECT c.id, c.cidadao_id, c.nome, c.linha_cuidado, c.prioridade, c.escore, c.pontos, c.alerta_vital,
       CASE WHEN c.sinc IS NULL THEN 'SINCRONO' ELSE coalesce(c.modalidade_faixa, 'SINCRONO') END,
       c.sinc, c.assinc, c.falhas, c.alerta_desc, c.alerta_prazo,
       c.categoria,
       CASE c.categoria
           WHEN 'ALERTA'         THEN c.alerta_prazo
           WHEN 'TENTATIVA'      THEN c.falha_sinc + make_interval(hours => fn_param('RETENTATIVA_HORAS')::int)
           WHEN 'NOVO'           THEN c.incluido_em
           WHEN 'RECLASSIFICADO' THEN c.calculada_em
           WHEN 'REAVALIACAO'    THEN c.sinc + make_interval(days => c.reavaliacao_sincrona_dias)
           ELSE c.sinc + make_interval(days => coalesce(c.intervalo_pactuado_dias, c.intervalo_padrao_dias,
                                                        fn_param('INTERVALO_SEM_MATRIZ_DIAS')::int))
       END,
       CASE WHEN c.prioridade = 'BAIXA' AND c.sinc IS NOT NULL THEN
           greatest(c.sinc, coalesce(c.assinc, c.sinc))
           + make_interval(days => CASE coalesce(c.questionarios_por_mes,
                                                 fn_param('QUESTIONARIOS_POR_MES_PADRAO')::int)
                                       WHEN 4 THEN 7 WHEN 2 THEN 15 ELSE 30 END)
       END
  FROM cat c
$$;

CREATE OR REPLACE VIEW vw_situacao AS
SELECT * FROM fn_situacao(fn_agora());

-- -----------------------------------------------------------------------------
-- Fila diária do operador (item 6.6).
--   1. Alertas com prazo (24 h e 72 h) entram antes de tudo.
--   2. A capacidade restante é dividida: 30 % novos, 30 % acompanhamentos,
--      25 % reavaliações de automonitoramento, 10 % tentativas e o resto
--      (no mínimo 5 %) para reclassificados.
--   3. Vagas não usadas por uma categoria vão para os demais casos, por escore.
--   Um cidadão aparece uma só vez (o contato cobre todas as suas linhas).
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_fila_do_dia(p_capacidade int, p_ref timestamptz DEFAULT fn_agora())
RETURNS TABLE (
    posicao     int,
    categoria   text,
    cidadao_id  bigint,
    cidadao     text,
    linhas      text,
    prioridade  text,
    escore      int,
    devido_em   timestamptz,
    motivo      text
)
LANGUAGE plpgsql STABLE AS $$
#variable_conflict use_column
DECLARE
    v_fim timestamptz := date_trunc('day', p_ref) + interval '1 day';
BEGIN
    RETURN QUERY
    WITH s AS (
        SELECT * FROM fn_situacao(p_ref)
    ),
    cand AS (
        SELECT DISTINCT ON (s.cidadao_id) s.*,
               (SELECT string_agg(DISTINCT s2.linha_cuidado, ', ') FROM s s2
                 WHERE s2.cidadao_id = s.cidadao_id) AS linhas
          FROM s
         WHERE s.categoria = 'ALERTA'            -- alerta entra sempre, vencido ou não
            OR s.devido_sincrono < v_fim         -- demais: vencem até o fim do dia
         ORDER BY s.cidadao_id, (s.categoria = 'ALERTA') DESC, s.prazo_alerta NULLS LAST,
                  s.escore DESC NULLS LAST, s.devido_sincrono
    ),
    resto AS (
        SELECT greatest(p_capacidade - count(*) FILTER (WHERE categoria = 'ALERTA'), 0)::int AS r FROM cand
    ),
    cota AS (
        SELECT x.cat, floor(r.r * fn_param(x.par) / 100)::int AS q
          FROM resto r,
               (VALUES ('NOVO','FILA_PCT_NOVOS'), ('ACOMPANHAMENTO','FILA_PCT_ACOMPANHAMENTO'),
                       ('REAVALIACAO','FILA_PCT_REAVALIACAO'), ('TENTATIVA','FILA_PCT_TENTATIVAS')) x(cat, par)
    ),
    cota_final AS (
        SELECT cat, q FROM cota
        UNION ALL
        SELECT 'RECLASSIFICADO', r.r - (SELECT sum(q) FROM cota)::int FROM resto r
    ),
    ord AS (
        SELECT c.*, row_number() OVER (PARTITION BY c.categoria
                                       ORDER BY c.escore DESC NULLS LAST, c.devido_sincrono) AS rn
          FROM cand c
         WHERE c.categoria <> 'ALERTA'
    ),
    sel1 AS (
        SELECT o.* FROM ord o JOIN cota_final cf ON cf.cat = o.categoria WHERE o.rn <= cf.q
    ),
    sel2 AS (
        SELECT o.* FROM ord o
         WHERE NOT EXISTS (SELECT 1 FROM sel1 WHERE sel1.cidadao_id = o.cidadao_id)
         ORDER BY o.escore DESC NULLS LAST, o.devido_sincrono
         LIMIT greatest((SELECT r FROM resto) - (SELECT count(*) FROM sel1), 0)
    ),
    final AS (
        SELECT 0 AS grp, c.prazo_alerta AS k1, c.escore, c.devido_sincrono, c.categoria, c.cidadao_id,
               c.cidadao, c.linhas, c.prioridade, c.alerta AS motivo
          FROM cand c WHERE c.categoria = 'ALERTA'
        UNION ALL
        SELECT 1, NULL, o.escore, o.devido_sincrono, o.categoria, o.cidadao_id, o.cidadao, o.linhas,
               o.prioridade,
               CASE o.categoria
                   WHEN 'NOVO'           THEN '1º contato síncrono (TCLE e dados socioeconômicos)'
                   WHEN 'TENTATIVA'      THEN 'Nova tentativa: contato anterior sem sucesso'
                   WHEN 'RECLASSIFICADO' THEN 'Prioridade subiu para ' || o.prioridade || ' desde o último contato'
                   WHEN 'REAVALIACAO'    THEN 'Reavaliação síncrona trimestral do automonitoramento'
                   ELSE 'Contato síncrono programado (' || o.prioridade || ')'
               END
          FROM (SELECT * FROM sel1 UNION ALL SELECT * FROM sel2) o
    )
    SELECT row_number() OVER (ORDER BY f.grp, f.k1, f.escore DESC NULLS LAST, f.devido_sincrono)::int,
           f.categoria, f.cidadao_id, f.cidadao, f.linhas, f.prioridade, f.escore, f.devido_sincrono, f.motivo
      FROM final f
     ORDER BY 1;
END $$;

-- Questionários de automonitoramento (prioridade BAIXA) que já devem ser enviados.
CREATE OR REPLACE VIEW vw_envios_assincronos AS
SELECT s.acompanhamento_id, s.cidadao_id, s.cidadao, s.linha_cuidado, s.escore,
       s.ultimo_assincrono, s.devido_assincrono
  FROM fn_situacao(fn_agora()) s
 WHERE s.devido_assincrono <= fn_agora()
 ORDER BY s.devido_assincrono;

-- Painel da supervisão: tudo o que está pendente.
CREATE OR REPLACE VIEW vw_alertas_pendentes AS
SELECT al.id AS alerta_id, al.status, al.tipo, g.codigo AS gatilho, al.descricao,
       ci.nome AS cidadao, ac.linha_cuidado, al.criado_em, al.prazo_em,
       al.status = 'ABERTO' AND al.prazo_em < fn_agora() AS atrasado,
       al.contatado_em, al.exige_contato
  FROM alerta al
  JOIN acompanhamento ac ON ac.id = al.acompanhamento_id
  JOIN cidadao ci ON ci.id = ac.cidadao_id
  LEFT JOIN gatilho g ON g.id = al.gatilho_id
 WHERE al.status IN ('ABERTO','CONTATADO')
 ORDER BY al.status, al.prazo_em NULLS LAST;

-- Indicador 5 do protocolo (cap. 13): contato no prazo.
CREATE OR REPLACE VIEW vw_indicador_prazo AS
SELECT date_trunc('month', al.criado_em)::date AS mes,
       al.tipo,
       count(*) AS alertas,
       count(*) FILTER (WHERE al.contatado_em <= al.prazo_em) AS contatados_no_prazo,
       round(100.0 * count(*) FILTER (WHERE al.contatado_em <= al.prazo_em) / count(*), 1) AS pct_no_prazo
  FROM alerta al
 WHERE al.exige_contato AND al.status <> 'CANCELADO'
   AND (al.contatado_em IS NOT NULL OR al.prazo_em < fn_agora())   -- prazo ainda correndo não conta
 GROUP BY 1, 2
 ORDER BY 1, 2;

-- Histórico legível de classificações (o "porquê" de cada mudança).
CREATE OR REPLACE VIEW vw_historico_classificacao AS
SELECT cl.acompanhamento_id, ci.nome AS cidadao, ac.linha_cuidado, cl.calculada_em, cl.motivo,
       cl.pontos_a AS a, cl.pontos_b AS b, cl.pontos_c AS c, cl.pontos_d AS d, cl.pontos_e AS e,
       cl.escore, cl.prioridade, cl.alerta_vital, cl.modalidade, cl.adesao_pct
  FROM classificacao cl
  JOIN acompanhamento ac ON ac.id = cl.acompanhamento_id
  JOIN cidadao ci ON ci.id = ac.cidadao_id
 ORDER BY cl.acompanhamento_id, cl.calculada_em, cl.id;

-- Critérios e gatilhos que sustentam a classificação atual (explicação para o profissional).
CREATE OR REPLACE VIEW vw_explicacao_atual AS
SELECT ac.id AS acompanhamento_id, ci.nome AS cidadao, ac.linha_cuidado,
       e->>'dimensao' AS dimensao, e->>'nivel' AS nivel, (e->>'pontos')::int AS pontos,
       e->>'descricao' AS criterio, e->'motivos' AS motivos
  FROM acompanhamento ac
  JOIN cidadao ci ON ci.id = ac.cidadao_id
  JOIN classificacao cl ON cl.id = ac.classificacao_atual_id
  CROSS JOIN LATERAL jsonb_array_elements(cl.detalhe->'criterios') e
 WHERE (e->>'conta')::boolean
UNION ALL
SELECT ac.id, ci.nome, ac.linha_cuidado,
       'GATILHO', g->>'efeito', NULL, g->>'descricao', g->'motivos'
  FROM acompanhamento ac
  JOIN cidadao ci ON ci.id = ac.cidadao_id
  JOIN classificacao cl ON cl.id = ac.classificacao_atual_id
  CROSS JOIN LATERAL jsonb_array_elements(cl.detalhe->'gatilhos') g
 ORDER BY 1, 4;

-- -----------------------------------------------------------------------------
-- Todas as funções do schema enxergam o schema telemon, de onde forem chamadas.
-- -----------------------------------------------------------------------------
DO $$
DECLARE f record;
BEGIN
    FOR f IN SELECT p.oid::regprocedure AS sig
               FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
              WHERE n.nspname = 'telemon' AND p.prokind = 'f'
    LOOP
        EXECUTE format('ALTER FUNCTION %s SET search_path = telemon, public', f.sig);
    END LOOP;
END $$;
