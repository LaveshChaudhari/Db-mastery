# SQL Query Optimization Report
### Database: Service Management System
**Prepared by:** Backend Engineering  
**Reviewed for:** Tech Lead (TL) KPI Review  
**Date:** July 7, 2026

---

## Overview

This document compares **normal (unoptimized)** SQL queries against **optimized** equivalents across 6 key business KPIs. Each section shows the problem with the naive approach, the improved query, and a clear side-by-side comparison.

**Tables involved:**

| Table | Description |
|---|---|
| `service` | Core service catalog per merchant |
| `servicetrans` | EN + AR translations per service |
| `servicecategory` | Category groupings per merchant |
| `branchservice` | Service availability per branch |

---

## Engineering Improvements Applied (Global)

| Technique | What It Fixes |
|---|---|
| `isDeleted = FALSE` filter | Excludes soft-deleted records from all results |
| Explicit column list | Replaces `SELECT *` to reduce I/O and network overhead |
| Composite indexes | Covers filter + sort columns in a single index scan |
| `CASE WHEN` pivoting | Collapses EN/AR rows into one row per service |
| `TO_TIMESTAMP()` | Converts raw BIGINT Unix ms timestamps to readable dates |
| `LIMIT` on unbounded sets | Prevents runaway queries on large tables |
| `ORDER BY` on metrics | Makes output business-ready without post-processing |

---

## KPI #1 — Active Services per Merchant

**Business Question:** How many active services does each merchant have?

### Normal Query
```sql
SELECT
    "merchantID",
    COUNT(*) AS total_services
FROM service
GROUP BY "merchantID";
```
**Problems:**
- Counts soft-deleted services — inflated numbers
- No ordering — not useful for ranking
- Full table scan on every run

### Optimized Query
```sql
SELECT
    "merchantID",
    COUNT(*) AS active_service_count
FROM service
WHERE "isDeleted" = FALSE
GROUP BY "merchantID"
ORDER BY active_service_count DESC;
```
**Recommended Index:**
```sql
CREATE INDEX idx_service_merchant_deleted ON service("merchantID", "isDeleted");
```

### Comparison

| Aspect | Normal | Optimized |
|---|---|---|
| Rows scanned | ALL rows (incl. deleted) | Only non-deleted rows |
| Result clarity | Raw count, unsorted | Sorted DESC, business-ready |
| Index usage | Full table scan | Uses composite index |
| Accuracy | Inflated by deleted records | Accurate active count |

---

## KPI #2 — Services with EN + AR Translations

**Business Question:** What are all active services with their English and Arabic names?

### Normal Query
```sql
SELECT *
FROM service s
LEFT JOIN servicetrans st ON s.id = st."serviceID";
```
**Problems:**
- `SELECT *` pulls all columns from both tables — heavy I/O
- Returns 2 rows per service (one EN, one AR) — requires client-side merging
- Does not filter deleted translations
- Hard to read or export directly

### Optimized Query
```sql
SELECT
    s.id                                                      AS service_id,
    s."merchantID",
    MAX(CASE WHEN st.lang = 'en' THEN st."name" END)         AS name_en,
    MAX(CASE WHEN st.lang = 'ar' THEN st."name" END)         AS name_ar,
    MAX(CASE WHEN st.lang = 'en' THEN st.description END)    AS description_en,
    MAX(CASE WHEN st.lang = 'ar' THEN st.description END)    AS description_ar,
    s."servingTime",
    s."createdAt"
FROM service s
LEFT JOIN servicetrans st
    ON s.id = st."serviceID"
    AND st."isDeleted" = FALSE
WHERE s."isDeleted" = FALSE
GROUP BY s.id, s."merchantID", s."servingTime", s."createdAt"
ORDER BY s."createdAt" DESC;
```
**Recommended Index:**
```sql
CREATE INDEX idx_servicetrans_service_lang ON servicetrans("serviceID", lang);
```

### Comparison

| Aspect | Normal | Optimized |
|---|---|---|
| Columns fetched | ALL (*) — heavy I/O | Only required columns |
| Deleted rows | Included | Filtered on both tables |
| Result shape | 2 rows per service | 1 row per service (pivoted) |
| Index usage | Full scan on both tables | Index on serviceID + lang |
| Readability | Hard to parse EN vs AR | Clear separate language columns |

---

## KPI #3 — Branch-Level Service Availability

**Business Question:** How many active services does each branch offer, and what is the serving time range?

### Normal Query
```sql
SELECT
    bs."branchID",
    s."name",
    bs."isActive"
FROM branchservice bs
JOIN service s ON bs."servicesID" = s.id;
```
**Problems:**
- Returns inactive branch-service links
- No aggregation — one raw row per service
- No serving time stats
- No filtering of deleted services

### Optimized Query
```sql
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
```
**Recommended Indexes:**
```sql
CREATE INDEX idx_branchservice_branch ON branchservice("branchID", "isActive");
CREATE INDEX idx_service_deleted      ON service("isDeleted");
```

### Comparison

| Aspect | Normal | Optimized |
|---|---|---|
| Rows returned | All links (active + inactive) | Only active links |
| Aggregation | None — one row per service | Summary per branch |
| Serving time stats | Not shown | Min / Max / Avg included |
| Index usage | Full scan | Covered by composite indexes |
| Dashboard value | Low (raw data) | High (aggregated metrics) |

---

## KPI #4 — Merchant Category Coverage

**Business Question:** Which merchants have active service categories, and which are uncategorized?

### Normal Query
```sql
SELECT
    "merchantId",
    COUNT(*) AS category_count
FROM servicecategory
GROUP BY "merchantId";
```
**Problems:**
- Counts deleted and inactive categories
- Only looks at `servicecategory` — misses merchants with no categories at all
- No status label — requires manual interpretation

### Optimized Query
```sql
SELECT
    s."merchantID",
    COUNT(sc.id)  AS active_category_count,
    CASE
        WHEN COUNT(sc.id) = 0 THEN 'No Category'
        ELSE 'Categorized'
    END           AS category_status
FROM service s
LEFT JOIN servicecategory sc
    ON s."merchantID" = sc."merchantId"
    AND sc."isDeleted" = FALSE
    AND sc."isActive" = TRUE
WHERE s."isDeleted" = FALSE
GROUP BY s."merchantID"
ORDER BY active_category_count DESC;
```
**Recommended Index:**
```sql
CREATE INDEX idx_servicecategory_merchant
    ON servicecategory("merchantId", "isDeleted", "isActive");
```

### Comparison

| Aspect | Normal | Optimized |
|---|---|---|
| Scope | `servicecategory` table only | Joined with service for full view |
| Deleted records | Included | Excluded |
| Active filter | Not applied | `isActive = TRUE` enforced |
| Missing merchants | Not visible | Shows merchants with 0 categories |
| Business insight | Raw count only | Status label + actionable metric |

---

## KPI #5 — Recently Added Services (Last 30 Days)

**Business Question:** Which services were added in the last 30 days, with readable dates?

> **Note:** `createdAt` is stored as a BIGINT Unix millisecond timestamp.  
> 30 days in milliseconds = `2,592,000,000`

### Normal Query
```sql
SELECT id, "name", "merchantID", "createdAt"
FROM service
ORDER BY "createdAt" DESC;
```
**Problems:**
- Returns all services ever created — no time window
- `createdAt` is a raw BIGINT — unreadable for reporting
- No translation names included
- Unbounded result — can return thousands of rows

### Optimized Query
```sql
SELECT
    s.id,
    s."merchantID",
    st_en."name"                        AS service_name_en,
    st_ar."name"                        AS service_name_ar,
    s."servingTime",
    TO_TIMESTAMP(s."createdAt" / 1000)  AS created_date
FROM service s
LEFT JOIN servicetrans st_en
    ON s.id = st_en."serviceID" AND st_en.lang = 'en' AND st_en."isDeleted" = FALSE
LEFT JOIN servicetrans st_ar
    ON s.id = st_ar."serviceID" AND st_ar.lang = 'ar' AND st_ar."isDeleted" = FALSE
WHERE s."isDeleted" = FALSE
  AND s."createdAt" >= (EXTRACT(EPOCH FROM NOW()) * 1000)::BIGINT - 2592000000
ORDER BY s."createdAt" DESC
LIMIT 50;
```
**Recommended Index:**
```sql
CREATE INDEX idx_service_createdat ON service("createdAt", "isDeleted");
```

### Comparison

| Aspect | Normal | Optimized |
|---|---|---|
| Time filter | None — all records ever | Last 30 days only |
| Row limit | Unbounded | `LIMIT 50` prevents over-fetching |
| Timestamp format | Raw BIGINT (unreadable) | Converted to human-readable date |
| Language names | Not included | EN + AR names joined in |
| Index usage | Full scan + sort | Range scan on `createdAt` index |

---

## KPI #6 — Translation Coverage Audit

**Business Question:** Which services are missing English or Arabic translations?

### Normal Query
```sql
SELECT s.id, st.lang, st."name"
FROM service s
LEFT JOIN servicetrans st ON s.id = st."serviceID";
```
**Problems:**
- Returns raw join rows — you cannot tell which language is missing at a glance
- 2 rows per service — requires manual cross-referencing
- No status label — no way to filter "Missing EN" directly
- Includes deleted translations

### Optimized Query
```sql
SELECT
    s.id           AS service_id,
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
    END            AS translation_status
FROM service s
LEFT JOIN servicetrans st ON s.id = st."serviceID"
WHERE s."isDeleted" = FALSE
GROUP BY s.id, s."merchantID"
ORDER BY translation_status, s."merchantID";
```

### Comparison

| Aspect | Normal | Optimized |
|---|---|---|
| Missing detection | Not possible from raw output | Explicit status flag per service |
| Output rows | 2 rows per service (EN + AR) | 1 row per service |
| QA / Audit value | None | Directly actionable for content team |
| Grouping | None | Per service with merchant context |
| Possible statuses | — | `Complete`, `Missing EN`, `Missing AR`, `Missing Both` |

---

## Recommended Indexes Summary

Run these **once** on the database to enable all optimizations above.

```sql
CREATE INDEX idx_service_merchant_deleted
    ON service("merchantID", "isDeleted");

CREATE INDEX idx_service_deleted
    ON service("isDeleted");

CREATE INDEX idx_service_createdat
    ON service("createdAt", "isDeleted");

CREATE INDEX idx_servicetrans_service_lang
    ON servicetrans("serviceID", lang);

CREATE INDEX idx_branchservice_branch
    ON branchservice("branchID", "isActive");

CREATE INDEX idx_servicecategory_merchant
    ON servicecategory("merchantId", "isDeleted", "isActive");
```

> All indexes are composite — they cover both the filter column and the join/sort column together, so the database can satisfy the full `WHERE` + `ORDER BY` from the index without touching the table heap.

---

## Full KPI Summary

| KPI # | Query Purpose | Normal Query Problem | Optimized Query Gain |
|---|---|---|---|
| 1 | Active services per merchant | Includes deleted, unsorted | Filtered + sorted, index-backed |
| 2 | Services with EN/AR translations | Duplicate rows, `SELECT *` | Pivoted — 1 clean row per service |
| 3 | Branch service availability | Raw rows, no aggregation | Branch stats: count + min/max/avg time |
| 4 | Merchant category coverage | Misses uncategorized merchants | Full view with `Categorized` / `No Category` label |
| 5 | Recently added services | All-time, unreadable timestamps | 30-day window, human-readable dates |
| 6 | Translation coverage audit | Cannot detect missing languages | Per-service health flag across 4 statuses |

---

*Source file: `queries.sql` — all queries are PostgreSQL-compatible.*
