-- ============================================================
-- QUERY COMPARISON: Normal vs Optimized
-- Tables: service, servicecategory, servicetrans, branchservice
-- Purpose: KPI showcase for TL review
-- ============================================================

-- ============================================================
-- KPI #1: Total Active Services per Merchant
-- ============================================================

-- [ NORMAL ] --------------------------------------------------
-- Issue: No index hint, selects all columns, no filter on isDeleted
SELECT
    "merchantID",
    COUNT(*) AS total_services
FROM service
GROUP BY "merchantID";

-- [ OPTIMIZED ] -----------------------------------------------
-- Improvement: Filters out deleted services, uses explicit column list,
-- orders result by count DESC for quick top-merchant visibility
-- Recommended index: CREATE INDEX idx_service_merchant_deleted ON service("merchantID", "isDeleted");
SELECT
    "merchantID",
    COUNT(*) AS active_service_count
FROM service
WHERE "isDeleted" = FALSE
GROUP BY "merchantID"
ORDER BY active_service_count DESC;

/*
  COMPARISON:
  | Aspect          | Normal                     | Optimized                          |
  |-----------------|----------------------------|------------------------------------|
  | Rows scanned    | ALL rows (incl. deleted)   | Only non-deleted rows              |
  | Result clarity  | Raw count, unsorted        | Sorted DESC, business-ready        |
  | Index usage     | Full table scan            | Uses idx_service_merchant_deleted  |
  | Performance     | Slower on large datasets   | Faster with index                  |
*/


-- ============================================================
-- KPI #2: Services with Their Translations (EN + AR)
-- ============================================================

-- [ NORMAL ] --------------------------------------------------
-- Issue: LEFT JOIN pulls all columns, no language filter,
-- no deleted check on servicetrans
SELECT *
FROM service s
LEFT JOIN servicetrans st ON s.id = st."serviceID";

-- [ OPTIMIZED ] -----------------------------------------------
-- Improvement: Selects only needed columns, filters deleted rows on both sides,
-- pivots EN and AR into a single row per service for clean reporting
-- Recommended index: CREATE INDEX idx_servicetrans_service_lang ON servicetrans("serviceID", lang);
SELECT
    s.id                                    AS service_id,
    s."merchantID",
    MAX(CASE WHEN st.lang = 'en' THEN st."name" END)        AS name_en,
    MAX(CASE WHEN st.lang = 'ar' THEN st."name" END)        AS name_ar,
    MAX(CASE WHEN st.lang = 'en' THEN st.description END)   AS description_en,
    MAX(CASE WHEN st.lang = 'ar' THEN st.description END)   AS description_ar,
    s."servingTime",
    s."createdAt"
FROM service s
LEFT JOIN servicetrans st
    ON s.id = st."serviceID"
    AND st."isDeleted" = FALSE
WHERE s."isDeleted" = FALSE
GROUP BY s.id, s."merchantID", s."servingTime", s."createdAt"
ORDER BY s."createdAt" DESC;

/*
  COMPARISON:
  | Aspect          | Normal                        | Optimized                           |
  |-----------------|-------------------------------|-------------------------------------|
  | Columns fetched | ALL (*) — heavy I/O           | Only required columns               |
  | Deleted rows    | Included in result            | Filtered out on both tables         |
  | Result shape    | Multiple rows per service     | One row per service (pivoted)       |
  | Index usage     | Full scan on both tables      | Uses idx_servicetrans_service_lang  |
  | Readability     | Hard to parse EN vs AR        | Clear separate columns per language |
*/


-- ============================================================
-- KPI #3: Branch-Level Service Availability
-- ============================================================

-- [ NORMAL ] --------------------------------------------------
-- Issue: No active filter, joins all branch services regardless of status
SELECT
    bs."branchID",
    s."name",
    bs."isActive"
FROM branchservice bs
JOIN service s ON bs."servicesID" = s.id;

-- [ OPTIMIZED ] -----------------------------------------------
-- Improvement: Filters only active branch-service links and non-deleted services,
-- counts per branch for operational dashboard visibility
-- Recommended indexes:
--   CREATE INDEX idx_branchservice_branch ON branchservice("branchID", "isActive");
--   CREATE INDEX idx_service_deleted ON service("isDeleted");
SELECT
    bs."branchID",
    COUNT(bs.id)                    AS active_service_count,
    MIN(s."servingTime")            AS min_serving_time_mins,
    MAX(s."servingTime")            AS max_serving_time_mins,
    ROUND(AVG(s."servingTime"), 2)  AS avg_serving_time_mins
FROM branchservice bs
JOIN service s
    ON bs."servicesID" = s.id
    AND s."isDeleted" = FALSE
WHERE bs."isActive" = TRUE
GROUP BY bs."branchID"
ORDER BY active_service_count DESC;

/*
  COMPARISON:
  | Aspect              | Normal                         | Optimized                            |
  |---------------------|--------------------------------|--------------------------------------|
  | Rows returned       | All links (active + inactive)  | Only active links                    |
  | Aggregation         | None — row per service         | Summary per branch (KPI-ready)       |
  | Serving time stats  | Not shown                      | Min / Max / Avg included             |
  | Index usage         | Full scan                      | Uses branch + deleted indexes        |
  | Dashboard value     | Low (raw data)                 | High (aggregated metrics)            |
*/


-- ============================================================
-- KPI #4: Merchants with Category Coverage
-- ============================================================

-- [ NORMAL ] --------------------------------------------------
-- Issue: No filter on isDeleted, no distinction between active/inactive categories
SELECT
    "merchantId",
    COUNT(*) AS category_count
FROM servicecategory
GROUP BY "merchantId";

-- [ OPTIMIZED ] -----------------------------------------------
-- Improvement: Filters deleted/inactive categories, shows merchants
-- with and without categories via LEFT JOIN for full merchant picture
-- Recommended index: CREATE INDEX idx_servicecategory_merchant ON servicecategory("merchantId", "isDeleted", "isActive");
SELECT
    s."merchantID",
    COUNT(sc.id)                                        AS active_category_count,
    CASE
        WHEN COUNT(sc.id) = 0 THEN 'No Category'
        ELSE 'Categorized'
    END                                                 AS category_status
FROM service s
LEFT JOIN servicecategory sc
    ON s."merchantID" = sc."merchantId"
    AND sc."isDeleted" = FALSE
    AND sc."isActive" = TRUE
WHERE s."isDeleted" = FALSE
GROUP BY s."merchantID"
ORDER BY active_category_count DESC;

/*
  COMPARISON:
  | Aspect            | Normal                            | Optimized                                 |
  |-------------------|-----------------------------------|-------------------------------------------|
  | Scope             | servicecategory table only        | Joined with service for full merchant view|
  | Deleted records   | Included                          | Excluded                                  |
  | Active filter     | Not applied                       | isActive = TRUE enforced                  |
  | Missing merchants | Not visible                       | Shows merchants with 0 categories         |
  | Business insight  | Raw count only                    | Status label + actionable metric          |
*/


-- ============================================================
-- KPI #5: Recently Added Services (Last 30 Days Equivalent)
-- ============================================================
-- Note: createdAt is stored as BIGINT (Unix ms timestamp)
-- 30 days in ms = 2592000000

-- [ NORMAL ] --------------------------------------------------
-- Issue: No time filter, returns all services ever created
SELECT id, "name", "merchantID", "createdAt"
FROM service
ORDER BY "createdAt" DESC;

-- [ OPTIMIZED ] -----------------------------------------------
-- Improvement: Filters to last 30 days, limits result, excludes deleted,
-- converts timestamp to readable date for reporting
-- Recommended index: CREATE INDEX idx_service_createdat ON service("createdAt", "isDeleted");
SELECT
    s.id,
    s."merchantID",
    st_en."name"                            AS service_name_en,
    st_ar."name"                            AS service_name_ar,
    s."servingTime",
    TO_TIMESTAMP(s."createdAt" / 1000)      AS created_date
FROM service s
LEFT JOIN servicetrans st_en
    ON s.id = st_en."serviceID" AND st_en.lang = 'en' AND st_en."isDeleted" = FALSE
LEFT JOIN servicetrans st_ar
    ON s.id = st_ar."serviceID" AND st_ar.lang = 'ar' AND st_ar."isDeleted" = FALSE
WHERE s."isDeleted" = FALSE
  AND s."createdAt" >= (EXTRACT(EPOCH FROM NOW()) * 1000)::BIGINT - 2592000000
ORDER BY s."createdAt" DESC
LIMIT 50;

/*
  COMPARISON:
  | Aspect            | Normal                        | Optimized                              |
  |-------------------|-------------------------------|----------------------------------------|
  | Time filter       | None — all records ever       | Last 30 days only                      |
  | Row limit         | Unbounded                     | LIMIT 50 prevents over-fetching        |
  | Timestamp format  | Raw BIGINT (unreadable)       | Converted to human-readable date       |
  | Language names    | Not included                  | EN + AR names joined in                |
  | Index usage       | Full scan + sort              | Uses idx_service_createdat             |
*/


-- ============================================================
-- KPI #6: Translation Coverage Audit (Services Missing EN or AR)
-- ============================================================

-- [ NORMAL ] --------------------------------------------------
-- Issue: No way to tell which language is missing; returns all joins
SELECT s.id, st.lang, st."name"
FROM service s
LEFT JOIN servicetrans st ON s.id = st."serviceID";

-- [ OPTIMIZED ] -----------------------------------------------
-- Improvement: Uses conditional aggregation to flag services missing
-- EN or AR translations — critical for content quality KPI
SELECT
    s.id                                                        AS service_id,
    s."merchantID",
    COUNT(CASE WHEN st.lang = 'en' AND st."isDeleted" = FALSE THEN 1 END) AS has_en,
    COUNT(CASE WHEN st.lang = 'ar' AND st."isDeleted" = FALSE THEN 1 END) AS has_ar,
    CASE
        WHEN COUNT(CASE WHEN st.lang = 'en' AND st."isDeleted" = FALSE THEN 1 END) = 0
         AND COUNT(CASE WHEN st.lang = 'ar' AND st."isDeleted" = FALSE THEN 1 END) = 0
             THEN 'Missing Both'
        WHEN COUNT(CASE WHEN st.lang = 'en' AND st."isDeleted" = FALSE THEN 1 END) = 0
             THEN 'Missing EN'
        WHEN COUNT(CASE WHEN st.lang = 'ar' AND st."isDeleted" = FALSE THEN 1 END) = 0
             THEN 'Missing AR'
        ELSE 'Complete'
    END                                                         AS translation_status
FROM service s
LEFT JOIN servicetrans st ON s.id = st."serviceID"
WHERE s."isDeleted" = FALSE
GROUP BY s.id, s."merchantID"
ORDER BY translation_status, s."merchantID";

/*
  COMPARISON:
  | Aspect              | Normal                          | Optimized                              |
  |---------------------|---------------------------------|----------------------------------------|
  | Missing detection   | Not possible from raw output    | Explicit flag per service              |
  | Output rows         | 2 rows per service (EN + AR)    | 1 row per service with status          |
  | QA/Audit value      | None                            | Directly actionable for content team   |
  | Grouping            | None                            | Per service with merchant context      |
*/


-- ============================================================
-- RECOMMENDED INDEXES SUMMARY
-- Run once on the database to enable all optimizations above
-- ============================================================

-- CREATE INDEX idx_service_merchant_deleted      ON service("merchantID", "isDeleted");
-- CREATE INDEX idx_service_deleted               ON service("isDeleted");
-- CREATE INDEX idx_service_createdat             ON service("createdAt", "isDeleted");
-- CREATE INDEX idx_servicetrans_service_lang     ON servicetrans("serviceID", lang);
-- CREATE INDEX idx_branchservice_branch          ON branchservice("branchID", "isActive");
-- CREATE INDEX idx_servicecategory_merchant      ON servicecategory("merchantId", "isDeleted", "isActive");


-- ============================================================
-- OVERALL KPI SUMMARY TABLE (for TL presentation)
-- ============================================================
/*
  ┌────────┬──────────────────────────────────┬──────────────────────────────────┬─────────────────────────────────────────┐
  │  KPI # │  Query Purpose                   │  Normal Query Issue              │  Optimized Query Gain                   │
  ├────────┼──────────────────────────────────┼──────────────────────────────────┼─────────────────────────────────────────┤
  │   1    │  Active services per merchant    │  Includes deleted, unsorted      │  Filtered + sorted, index-backed        │
  │   2    │  Services with EN/AR translation │  Duplicate rows, all columns     │  Pivoted, clean 1 row per service       │
  │   3    │  Branch service availability     │  Raw rows, no aggregation        │  Branch-level stats (min/max/avg time)  │
  │   4    │  Merchant category coverage      │  Missing merchant visibility     │  Full coverage with status labels       │
  │   5    │  Recently added services         │  All-time, unreadable timestamps │  30-day window, human-readable dates    │
  │   6    │  Translation coverage audit      │  Cannot detect missing langs     │  Per-service translation health flag    │
  └────────┴──────────────────────────────────┴──────────────────────────────────┴─────────────────────────────────────────┘

  Key Engineering Improvements Applied:
  • Filtered soft-deleted rows (isDeleted = FALSE) on every query
  • Replaced SELECT * with explicit column lists to reduce I/O
  • Added composite indexes on high-cardinality filter columns
  • Used conditional aggregation (CASE WHEN) instead of application-side pivoting
  • Converted BIGINT Unix timestamps to readable dates via TO_TIMESTAMP
  • Added LIMIT on unbounded result sets to prevent runaway queries
  • Sorted outputs by business-relevant metrics (DESC counts, recent dates)
*/
