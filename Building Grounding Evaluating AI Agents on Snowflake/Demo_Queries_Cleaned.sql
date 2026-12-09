-- LIVE DEMO RUN SHEET (copied from Demo_DDL_Cleaned.sql [M] and Agent_obserability_queries.sql [O])
-- Run top to bottom. Source line numbers are in each label.

USE ROLE <ROLE>;
USE WAREHOUSE <WH>;

-- ======================================================================================
-- SLIDE 16: the demo data
-- ======================================================================================

-- Answer key [M 71-75]
SELECT p.category, QUARTER(o.order_date) q,
       COUNT(*) orders, COUNT_IF(o.status='Returned') returned,
       SUM(IFF(o.status='Delivered', o.quantity*p.unit_price,0)) delivered_revenue
FROM AGENT_DEMO.RETAIL.ORDERS o JOIN AGENT_DEMO.RETAIL.PRODUCTS p USING(product_id)
GROUP BY 1,2 ORDER BY 1,2;

-- ======================================================================================
-- SLIDE 18: semantic view
-- ======================================================================================

-- [M 269]
DESCRIBE SEMANTIC VIEW AGENT_DEMO.RETAIL.RETAIL_ANALYTICS;

-- Then in Snowsight: AI & ML > Cortex Analyst > RETAIL_ANALYTICS, ask:
--   "What was delivered revenue for Electronics in each quarter of 2025?"  (expect 24807 / 26110 / 21107 / 25728)

-- ======================================================================================
-- SLIDE 19: production RAG
-- ======================================================================================

-- Stage holds 5 PDFs [M 291]
SELECT relative_path, size FROM DIRECTORY(@AGENT_DEMO.DOCS.POLICY_DOCS);   -- expect 5 PDFs

-- Parsed documents [M 309-311]
SELECT relative_path, policy_type, parsed:metadata:pageCount::int pages, LENGTH(parsed:content::string) chars,
       LEFT(parsed:content::string, 400) preview, parsed:error::string err
FROM AGENT_DEMO.DOCS.PARSED_DOCS ORDER BY 1;

-- 16 chunks [M 334-335]
SELECT relative_path, doc_title, COUNT(*) chunks, ROUND(AVG(LENGTH(chunk))) avg_len, MAX(LENGTH(chunk)) max_len
FROM AGENT_DEMO.DOCS.POLICY_CHUNKS GROUP BY 1,2 ORDER BY 1;

-- Chunks of the return policy [M 337-339]
SELECT chunk_id, LENGTH(chunk) len, chunk_with_context
FROM AGENT_DEMO.DOCS.POLICY_CHUNKS WHERE relative_path = 'return_refund_policy.pdf' ORDER BY chunk_index;

-- ======================================================================================
-- SLIDE 20: attributes and filters
-- ======================================================================================

-- No filter: top hit is Loyalty (wrong) [M 365-368]
SELECT r.value:chunk_id::string chunk_id, r.value:policy_type::string policy_type,
       LEFT(r.value:chunk_with_context::string, 150) snippet
FROM TABLE(FLATTEN(PARSE_JSON(SNOWFLAKE.CORTEX.SEARCH_PREVIEW('AGENT_DEMO.DOCS.POLICY_SEARCH',
  '{"query":"how long does it last","columns":["chunk_id","policy_type","chunk_with_context"],"limit":3}'))['results'])) r;

-- Filter POLICY_TYPE = Warranty: all Warranty (right) [M 376-380]
SELECT r.value:CHUNK_ID::string chunk_id, r.value:POLICY_TYPE::string policy_type,
       LEFT(r.value:CHUNK_WITH_CONTEXT::string, 150) snippet
FROM TABLE(FLATTEN(PARSE_JSON(SNOWFLAKE.CORTEX.SEARCH_PREVIEW('AGENT_DEMO.DOCS.POLICY_SEARCH',
  '{"query":"how long does it last","columns":["CHUNK_ID","POLICY_TYPE","CHUNK_WITH_CONTEXT"],"filter":{"@eq":{"POLICY_TYPE":"Warranty"}},"limit":3}'))['results'])) r;

-- OPTIONAL gotcha: lower-case attribute returns 0 rows [M 371-373]
SELECT r.value:chunk_id::string chunk_id, r.value:policy_type::string policy_type
FROM TABLE(FLATTEN(PARSE_JSON(SNOWFLAKE.CORTEX.SEARCH_PREVIEW('AGENT_DEMO.DOCS.POLICY_SEARCH',
  '{"query":"how long does it last","columns":["chunk_id","policy_type","chunk_with_context"],"filter":{"@eq":{"policy_type":"warranty"}},"limit":3}'))['results'])) r;

-- ======================================================================================
-- SLIDE 22: tools and instructions (hybrid question)
-- ======================================================================================

-- [M 455-460]
WITH r AS (
  SELECT PARSE_JSON(SNOWFLAKE.CORTEX.DATA_AGENT_RUN('AGENT_DEMO.AGENTS.RETAIL_ASSISTANT',
    $${"messages":[{"role":"user","content":[{"type":"text","text":"How many Electronics orders were returned in Q3 2025, and what is the Electronics return window?"}]}],"stream":false}$$)) j)
SELECT c.value:text::string AS answer_text
FROM r, LATERAL FLATTEN(input => r.j:content) c
WHERE c.value:type::string = 'text';

-- ======================================================================================
-- SLIDE 23: versions
-- ======================================================================================

-- [M 543-544]
SHOW VERSIONS IN AGENT AGENT_DEMO.AGENTS.RETAIL_ASSISTANT
  ->> SELECT "created_on","name","alias","is_default","comment" FROM $1 ORDER BY "created_on";

-- Same question on STAGING and PRODUCTION [M 550-561]
WITH r AS (
  SELECT PARSE_JSON(SNOWFLAKE.CORTEX.DATA_AGENT_RUN('AGENT_DEMO.AGENTS.RETAIL_ASSISTANT!STAGING',
    $${"messages":[{"role":"user","content":[{"type":"text","text":"How many orders were returned in each category?"}]}],"stream":false}$$)) j)
SELECT c.value:text::string AS answer_text
FROM r, LATERAL FLATTEN(input => r.j:content) c WHERE c.value:type::string = 'text';

WITH r AS (
  SELECT PARSE_JSON(SNOWFLAKE.CORTEX.DATA_AGENT_RUN('AGENT_DEMO.AGENTS.RETAIL_ASSISTANT!PRODUCTION',
    $${"messages":[{"role":"user","content":[{"type":"text","text":"How many orders were returned in each category?"}]}],"stream":false}$$)) j)
SELECT c.value:text::string AS answer_text
FROM r, LATERAL FLATTEN(input => r.j:content) c WHERE c.value:type::string = 'text';


--- Grant Access ---
-- =====================================================================================
CREATE ROLE IF NOT EXISTS AGENT_DEMO_USER COMMENT = 'Least-privilege role to chat with AGENT_DEMO.AGENTS.RETAIL_ASSISTANT';
GRANT DATABASE ROLE SNOWFLAKE.CORTEX_USER                            TO ROLE AGENT_DEMO_USER;
GRANT USAGE  ON DATABASE AGENT_DEMO                                  TO ROLE AGENT_DEMO_USER;
GRANT USAGE  ON SCHEMA AGENT_DEMO.AGENTS                             TO ROLE AGENT_DEMO_USER;
GRANT USAGE  ON SCHEMA AGENT_DEMO.RETAIL                             TO ROLE AGENT_DEMO_USER;
GRANT USAGE  ON SCHEMA AGENT_DEMO.DOCS                               TO ROLE AGENT_DEMO_USER;
GRANT USAGE  ON AGENT AGENT_DEMO.AGENTS.RETAIL_ASSISTANT             TO ROLE AGENT_DEMO_USER;
GRANT SELECT ON SEMANTIC VIEW AGENT_DEMO.RETAIL.RETAIL_ANALYTICS     TO ROLE AGENT_DEMO_USER;
GRANT SELECT ON ALL TABLES IN SCHEMA AGENT_DEMO.RETAIL               TO ROLE AGENT_DEMO_USER;  -- Analyst SQL runs as caller
GRANT USAGE  ON CORTEX SEARCH SERVICE AGENT_DEMO.DOCS.POLICY_SEARCH  TO ROLE AGENT_DEMO_USER;
GRANT USAGE  ON WAREHOUSE <YOUR_WAREHOUSE>                                   TO ROLE AGENT_DEMO_USER;
GRANT ROLE AGENT_DEMO_USER TO USER <YOUR_USER>;

--------------

-- ======================================================================================
-- SLIDE 24: access (model grant error 399504) [O 171-180]
-- ======================================================================================

USE SECONDARY ROLES NONE;          -- otherwise ACCOUNTADMIN quietly covers the missing grant
USE ROLE AGENT_DEMO_NO_MODEL;

SELECT CURRENT_ROLE() AS role, SNOWFLAKE.CORTEX.DATA_AGENT_RUN('AGENT_DEMO.AGENTS.RETAIL_ASSISTANT',
 $${"messages":[{"role":"user","content":[{"type":"text","text":"How many orders were cancelled in 2025?"}]}]}$$) AS resp;
-- -> {"code":"399504","message":"claude-sonnet-4-6 is not authorized ...","request_id":"..."}


USE ROLE ACCOUNTADMIN;
USE SECONDARY ROLES ALL;

-- Next: run the failed-turn queries on slide 27 (query 8 and 9). The fix is NOT run, so you can repeat the demo:
--   GRANT APPLICATION ROLE SNOWFLAKE."CORTEX-MODEL-ROLE-CLAUDE-SONNET-4-6" TO ROLE AGENT_DEMO_NO_MODEL;

-- ======================================================================================
-- SLIDE 26: cost across all interfaces (agent + CoWork)
-- ======================================================================================

-- [O 84-107]
WITH turns AS (
  SELECT RECORD_ATTRIBUTES:"ai.observability.record_id"::string                 AS record_id,
         START_TIMESTAMP                                                        AS started,
         LEFT(RECORD_ATTRIBUTES:"ai.observability.record_root.input"::string,55) AS question,
         RECORD_ATTRIBUTES:"snow.ai.observability.object.version.name"::string    AS version,
         RECORD_ATTRIBUTES:"snow.ai.observability.agent.thread_id"::string        AS thread_id,
         RECORD_ATTRIBUTES:"snow.ai.observability.agent.duration"::number/1000    AS latency_s
  FROM TABLE(SNOWFLAKE.LOCAL.GET_AI_OBSERVABILITY_EVENTS('AGENT_DEMO','AGENTS','RETAIL_ASSISTANT','CORTEX AGENT'))
  WHERE RECORD:name::string = 'AgentV2RequestResponseInfo'
    AND START_TIMESTAMP > DATEADD('hour', -24, CURRENT_TIMESTAMP())
), cost AS (
  SELECT REQUEST_ID, TOKENS, TOKEN_CREDITS, METADATA:interaction_interface::string AS interface
  FROM SNOWFLAKE.ACCOUNT_USAGE.CORTEX_AGENT_USAGE_HISTORY
  WHERE AGENT_NAME = 'RETAIL_ASSISTANT'
  UNION ALL
  SELECT REQUEST_ID, TOKENS, TOKEN_CREDITS, 'cowork' AS interface
  FROM SNOWFLAKE.ACCOUNT_USAGE.SNOWFLAKE_COWORK_USAGE_HISTORY
  WHERE AGENT_NAME = 'RETAIL_ASSISTANT'
)
SELECT t.started, t.question, t.version, t.thread_id, ROUND(t.latency_s,1) AS latency_s,
       c.interface, c.TOKENS AS billed_tokens, ROUND(c.TOKEN_CREDITS,4) AS credits
FROM turns t
LEFT JOIN cost c ON c.REQUEST_ID = t.record_id
ORDER BY t.started;

-- ======================================================================================
-- SLIDE 27: observability
-- ======================================================================================

-- Query 2: one row per turn [O 24-46]
WITH ev AS (
  SELECT * FROM TABLE(SNOWFLAKE.LOCAL.GET_AI_OBSERVABILITY_EVENTS('AGENT_DEMO','AGENTS','RETAIL_ASSISTANT','CORTEX AGENT'))
  WHERE START_TIMESTAMP > DATEADD('hour', -12, CURRENT_TIMESTAMP())
), turns AS (
  SELECT RECORD_ATTRIBUTES:"ai.observability.record_id"::string                AS record_id,
         START_TIMESTAMP                                                        AS started,
         LEFT(RECORD_ATTRIBUTES:"ai.observability.record_root.input"::string,60) AS question,
         RECORD_ATTRIBUTES:"snow.ai.observability.object.version.name"::string   AS version,
         RECORD_ATTRIBUTES:"snow.ai.observability.agent.duration"::number/1000   AS latency_s,
         RECORD_ATTRIBUTES:"snow.ai.observability.agent.status.code"::string     AS status
  FROM ev WHERE RECORD:name::string = 'AgentV2RequestResponseInfo'
), tok AS (
  SELECT RECORD_ATTRIBUTES:"ai.observability.record_id"::string AS record_id,
         COUNT(*)                                                                                 AS llm_steps,
         SUM(RECORD_ATTRIBUTES:"snow.ai.observability.agent.planning.token_count.input"::number)  AS input_tokens,
         SUM(RECORD_ATTRIBUTES:"snow.ai.observability.agent.planning.token_count.output"::number) AS output_tokens,
         SUM(RECORD_ATTRIBUTES:"snow.ai.observability.agent.planning.token_count.total"::number)  AS total_tokens
  FROM ev WHERE RECORD:name::string LIKE 'ReasoningAgentStep%' GROUP BY 1
)
SELECT t.started, t.question, t.version, ROUND(t.latency_s,1) latency_s, t.status,
       k.llm_steps, k.input_tokens, k.output_tokens, k.total_tokens, t.record_id
FROM turns t LEFT JOIN tok k USING (record_id)
ORDER BY t.started;




-- Query 3: Spans: where the time goes inside a turn
WITH ev AS (
  SELECT * FROM TABLE(SNOWFLAKE.LOCAL.GET_AI_OBSERVABILITY_EVENTS('AGENT_DEMO','AGENTS','RETAIL_ASSISTANT','CORTEX AGENT'))
  WHERE START_TIMESTAMP > DATEADD('hour', -24, CURRENT_TIMESTAMP())
), spans AS (
  SELECT RECORD_ATTRIBUTES:"ai.observability.record_id"::string AS record_id,
         START_TIMESTAMP,
         CASE
           WHEN RECORD:name::string LIKE 'ReasoningAgentStep%'      THEN 'llm'
           WHEN RECORD:name::string LIKE 'SemanticContextTool%'     THEN 'analyst_view'
           WHEN RECORD:name::string LIKE 'SystemExecuteSQLTool%'    THEN 'sql'
           WHEN RECORD:name::string LIKE 'CortexSearchService%'     THEN 'search'
           WHEN RECORD:name::string = 'AgentV2RequestResponseInfo'  THEN 'turn'
         END AS step,
         DATEDIFF('millisecond', START_TIMESTAMP, TIMESTAMP) / 1000 AS secs,
         RECORD_ATTRIBUTES:"ai.observability.record_root.input"::string AS question
         
  FROM ev
)
SELECT record_id as record_id,
       MIN(START_TIMESTAMP)                                  AS started,
       MAX(IFF(step = 'turn', LEFT(question, 55), NULL))     AS question,
       ROUND(SUM(IFF(step = 'turn',         secs, 0)), 1)    AS whole_turn_s,
       ROUND(SUM(IFF(step = 'llm',          secs, 0)), 1)    AS llm_planning_answer_s,
       COUNT_IF(step = 'llm')                                AS llm_steps,
       ROUND(SUM(IFF(step = 'analyst_view', secs, 0)), 1)    AS analyst_view_s,
       ROUND(SUM(IFF(step = 'sql',          secs, 0)), 1)    AS sql_s,
       ROUND(SUM(IFF(step = 'search',       secs, 0)), 1)    AS search_s,
       ROUND(SUM(IFF(step = 'turn', secs, 0))
           - SUM(IFF(step IN ('llm','analyst_view','sql','search'), secs, 0)), 1) AS other_s
FROM spans
WHERE step IS NOT NULL AND record_id IS NOT NULL
and record_id='<PASTE_REQUEST_ID>'
GROUP BY record_id
ORDER BY started;

-- Query 3: Why the planning takes time, its on 4th plan call 
SELECT
    RECORD_ATTRIBUTES:"ai.observability.record_id"::STRING AS record_id,
    RECORD:name::STRING AS planning_span,
    START_TIMESTAMP,
    TIMESTAMP,
    ROUND(
      DATEDIFF('millisecond', START_TIMESTAMP, TIMESTAMP) / 1000,
      2
    ) AS duration_seconds,
    RECORD_ATTRIBUTES:"snow.ai.observability.agent.planning.token_count.input"::NUMBER
        AS input_tokens,
    RECORD_ATTRIBUTES:"snow.ai.observability.agent.planning.token_count.output"::NUMBER
        AS output_tokens,
    RECORD_ATTRIBUTES:"snow.ai.observability.agent.planning.token_count.total"::NUMBER
        AS total_tokens
FROM TABLE(
  SNOWFLAKE.LOCAL.GET_AI_OBSERVABILITY_EVENTS(
    'AGENT_DEMO',
    'AGENTS',
    'RETAIL_ASSISTANT',
    'CORTEX AGENT'
  )
)
WHERE RECORD_ATTRIBUTES:"ai.observability.record_id"::STRING =
      '<PASTE_REQUEST_ID>'
  AND RECORD:name::STRING LIKE 'ReasoningAgentStep%'
ORDER BY START_TIMESTAMP;



-- Query 4: cost per turn joined to the trace [O 64-81]
WITH turns AS (
  SELECT RECORD_ATTRIBUTES:"ai.observability.record_id"::string                 AS record_id,
         LEFT(RECORD_ATTRIBUTES:"ai.observability.record_root.input"::string,55) AS question,
         RECORD_ATTRIBUTES:"snow.ai.observability.object.version.name"::string    AS version,
         RECORD_ATTRIBUTES:"snow.ai.observability.agent.duration"::number/1000    AS latency_s
  FROM TABLE(SNOWFLAKE.LOCAL.GET_AI_OBSERVABILITY_EVENTS('AGENT_DEMO','AGENTS','RETAIL_ASSISTANT','CORTEX AGENT'))
  WHERE RECORD:name::string = 'AgentV2RequestResponseInfo'
    AND START_TIMESTAMP > DATEADD('hour', -12, CURRENT_TIMESTAMP())
)
SELECT t.question, t.version, ROUND(t.latency_s,1) AS latency_s,
       u.TOKENS AS billed_tokens, ROUND(u.TOKEN_CREDITS,4) AS credits,
       u.METADATA:interaction_interface::string AS interface, u.USER_NAME
FROM turns t
JOIN SNOWFLAKE.ACCOUNT_USAGE.CORTEX_AGENT_USAGE_HISTORY u ON u.REQUEST_ID = t.record_id
ORDER BY u.START_TIME;

-- Query 8: failed turns [O 135-143]
SELECT START_TIMESTAMP,
       RECORD_ATTRIBUTES:"ai.observability.record_id"::string                 AS request_id,
       LEFT(RECORD_ATTRIBUTES:"ai.observability.record_root.input"::string,60) AS question,
       RECORD_ATTRIBUTES:"snow.ai.observability.object.version.name"::string    AS version,
       RECORD_ATTRIBUTES:"snow.ai.observability.agent.status.code"::string      AS status_code
FROM TABLE(SNOWFLAKE.LOCAL.GET_AI_OBSERVABILITY_EVENTS('AGENT_DEMO','AGENTS','RETAIL_ASSISTANT','CORTEX AGENT'))
WHERE RECORD:name::string = 'AgentV2RequestResponseInfo'
  AND RECORD_ATTRIBUTES:"snow.ai.observability.agent.status.code"::string <> '200'
ORDER BY START_TIMESTAMP DESC;

-- Query 9: root cause. Paste the request_id from query 8 [O 155-160 snow.ai.observability.token_count.total = 0]
SELECT e.START_TIMESTAMP, e.RECORD:name::string AS span, k.key, LEFT(k.value::string, 300) AS val
FROM TABLE(SNOWFLAKE.LOCAL.GET_AI_OBSERVABILITY_EVENTS('AGENT_DEMO','AGENTS','RETAIL_ASSISTANT','CORTEX AGENT')) e,
     LATERAL FLATTEN(e.RECORD_ATTRIBUTES) k
  WHERE e.RECORD_ATTRIBUTES:"ai.observability.record_id"::string = '<PASTE_REQUEST_ID_FROM_QUERY_8>'
ORDER BY e.START_TIMESTAMP;

-- ======================================================================================
-- SLIDE 28: evaluation
-- ======================================================================================

-- The 10 test questions [M 744-746]
SELECT id, track, category, TYPEOF(expected_output) t, ARRAY_SIZE(expected_output:ground_truth_invocations) n_inv,
       LEFT(input_query,60) q
FROM AGENT_DEMO.EVALS.RETAIL_ASSISTANT_EVAL_DS ORDER BY id;

-- Status of both evaluation runs [M 806-809]
USE DATABASE AGENT_DEMO;
USE SCHEMA AGENTS;
CALL EXECUTE_AI_EVALUATION('STATUS', OBJECT_CONSTRUCT('run_name','retail_production_v1_baseline'),
  '@AGENT_DEMO.AGENTS.EVAL_CONFIG_STAGE/cortex_project/retail_assistant_eval.resolved.yaml');
  
CALL EXECUTE_AI_EVALUATION('STATUS', OBJECT_CONSTRUCT('run_name','retail_staging_v2_candidate'),
  '@AGENT_DEMO.AGENTS.EVAL_CONFIG_STAGE/cortex_project/retail_assistant_eval_staging.resolved.yaml');

-- ======================================================================================
-- SLIDE 29: evaluation results
-- ======================================================================================

-- Query 5: average score per metric [O 110-116]
SELECT RUN_NAME, METRIC_NAME, COUNT(*) AS questions, ROUND(AVG(EVAL_AGG_SCORE), 3) AS avg_score
FROM (
  SELECT 'retail_production_v1_baseline' AS RUN_NAME, * FROM TABLE(SNOWFLAKE.LOCAL.GET_AI_EVALUATION_DATA('AGENT_DEMO','AGENTS','RETAIL_ASSISTANT','CORTEX AGENT','retail_production_v1_baseline'))
  UNION ALL
  SELECT 'retail_staging_v2_candidate', * FROM TABLE(SNOWFLAKE.LOCAL.GET_AI_EVALUATION_DATA('AGENT_DEMO','AGENTS','RETAIL_ASSISTANT','CORTEX AGENT','retail_staging_v2_candidate'))
)
GROUP BY 1, 2 ORDER BY 2, 1;

-- Query 6: per-question scores [O 119-125]
SELECT LEFT(INPUT, 55) AS question,
       MAX(IFF(METRIC_NAME='answer_correctness',      EVAL_AGG_SCORE, NULL)) AS correctness,
       MAX(IFF(METRIC_NAME='logical_consistency',     EVAL_AGG_SCORE, NULL)) AS consistency,
       MAX(IFF(METRIC_NAME='tool_execution_accuracy', EVAL_AGG_SCORE, NULL)) AS tool_exec,
       MAX(IFF(METRIC_NAME='tool_selection_accuracy', EVAL_AGG_SCORE, NULL)) AS tool_select
FROM TABLE(SNOWFLAKE.LOCAL.GET_AI_EVALUATION_DATA('AGENT_DEMO','AGENTS','RETAIL_ASSISTANT','CORTEX AGENT','retail_production_v1_baseline'))
GROUP BY 1 ORDER BY correctness, consistency;

-- Query 7: why a question lost points [O 128-131]
SELECT input, LEFT(REGEXP_REPLACE(output, '\\s+', ' '), 600) AS agent_answer, ground_truth,
       metric_calls AS judge_detail
FROM TABLE(SNOWFLAKE.LOCAL.GET_AI_EVALUATION_DATA('AGENT_DEMO','AGENTS','RETAIL_ASSISTANT','CORTEX AGENT','retail_production_v1_baseline'))
WHERE metric_name = 'answer_correctness' AND eval_agg_score < 1;

SELECT input, LEFT(REGEXP_REPLACE(output, '\\s+', ' '), 600) AS agent_answer, ground_truth,
       metric_calls AS judge_detail
FROM TABLE(SNOWFLAKE.LOCAL.GET_AI_EVALUATION_DATA('AGENT_DEMO','AGENTS','RETAIL_ASSISTANT','CORTEX AGENT','retail_production_v1_baseline'))
WHERE metric_name = 'logical_consistency' AND eval_agg_score < 1;










