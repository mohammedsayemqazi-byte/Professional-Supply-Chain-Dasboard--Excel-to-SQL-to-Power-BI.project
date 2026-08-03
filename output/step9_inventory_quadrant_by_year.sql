-- ============================================================
-- STEP 9 (revised): Inventory health quadrant, by SKU and Year
-- Option B — one fixed median benchmark across all 3 years,
-- so quadrant labels mean the same thing in 2024 and 2026 and
-- genuine year-over-year movement is visible.
-- Output: 30 rows (10 SKUs x 3 years)
-- ============================================================

DROP VIEW IF EXISTS view_inventory_quadrant;

CREATE VIEW view_inventory_quadrant AS
WITH sku_metrics AS (
    -- One row per SKU per year
    SELECT
        sku,
        year,
        (SUM(demand_fulfilled)::numeric / NULLIF(SUM(total_demand), 0)) * 100 AS fill_rate,
        AVG(cogs) / NULLIF(AVG(average_inventory), 0)                          AS inventory_turnover
    FROM view_fact_all
    GROUP BY sku, year
),
medians AS (
    -- A single benchmark computed across every SKU-year row,
    -- NOT grouped by year -- this is what makes the labels comparable over time
    SELECT
        PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY fill_rate)          AS med_fill,
        PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY inventory_turnover) AS med_turnover
    FROM sku_metrics
)
SELECT
    m.sku,
    m.year,
    ROUND(m.fill_rate::numeric, 2)          AS fill_rate,
    ROUND(m.inventory_turnover::numeric, 2) AS inventory_turnover,
    ROUND(md.med_fill::numeric, 2)          AS benchmark_fill_rate,
    ROUND(md.med_turnover::numeric, 2)      AS benchmark_turnover,
    CASE
        WHEN m.fill_rate >= md.med_fill AND m.inventory_turnover >= md.med_turnover
            THEN 'Healthy'
        WHEN m.fill_rate <  md.med_fill AND m.inventory_turnover >= md.med_turnover
            THEN 'Understocked'
        WHEN m.fill_rate >= md.med_fill AND m.inventory_turnover <  md.med_turnover
            THEN 'Overstocked'
        ELSE 'At Risk'
    END AS quadrant
FROM sku_metrics m
CROSS JOIN medians md;

-- ------------------------------------------------------------
-- Verify: expect 30 rows
-- ------------------------------------------------------------
-- SELECT COUNT(*) FROM view_inventory_quadrant;

-- ------------------------------------------------------------
-- See which SKUs changed quadrant between years
-- ------------------------------------------------------------
-- SELECT sku, year, fill_rate, inventory_turnover, quadrant,
--        LAG(quadrant) OVER (PARTITION BY sku ORDER BY year) AS prev_year_quadrant
-- FROM view_inventory_quadrant
-- ORDER BY sku, year;
