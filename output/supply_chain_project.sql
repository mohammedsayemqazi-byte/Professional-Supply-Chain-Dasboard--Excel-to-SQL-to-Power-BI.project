-- ============================================================
-- Supply Chain Analytics: Excel -> PostgreSQL -> Power BI
-- Companion script to supply_chain_sql_guide.md
-- Run top to bottom in pgAdmin's Query Tool, on a fresh
-- "supply_chain" database, AFTER importing the 4 CSVs described
-- in Steps 1-3 of the guide (dim_sku, fact_2024, fact_2025, fact_2026).
-- ============================================================

-- ---------- STEP 2: Tables ----------

CREATE TABLE dim_sku (
    sku            TEXT PRIMARY KEY NOT NULL,
    product_name   TEXT NOT NULL,
    category       TEXT NOT NULL
);

CREATE TABLE fact_2024 (
    report_date         DATE NOT NULL,
    month_name          TEXT NOT NULL,
    year                INT NOT NULL,
    sku                 TEXT NOT NULL REFERENCES dim_sku(sku),
    actual_demand        INT NOT NULL,
    daily_demand         NUMERIC(10,2) NOT NULL,
    forecast_demand      INT NOT NULL,
    lead_time_days       INT NOT NULL,
    z_score              NUMERIC(4,2) NOT NULL,
    cogs                 NUMERIC(12,2) NOT NULL,
    avg_inventory         INT NOT NULL,
    stockouts             INT NOT NULL,
    total_demand          INT NOT NULL,
    demand_fulfilled      INT NOT NULL,
    on_time_deliveries    INT NOT NULL,
    total_deliveries      INT NOT NULL,
    PRIMARY KEY (sku, report_date)
);

CREATE TABLE fact_2025 (LIKE fact_2024 INCLUDING ALL);
CREATE TABLE fact_2026 (LIKE fact_2024 INCLUDING ALL);

-- ---------- STEP 4: Sanity checks ----------
-- (run manually after import, not part of the build)
-- SELECT 'dim_sku' AS tbl, COUNT(*) FROM dim_sku
-- UNION ALL SELECT 'fact_2024', COUNT(*) FROM fact_2024
-- UNION ALL SELECT 'fact_2025', COUNT(*) FROM fact_2025
-- UNION ALL SELECT 'fact_2026', COUNT(*) FROM fact_2026;

-- ---------- STEP 5: Unified 3-year view ----------

CREATE VIEW vw_fact_all AS
SELECT * FROM fact_2024
UNION ALL
SELECT * FROM fact_2025
UNION ALL
SELECT * FROM fact_2026;

-- ---------- STEP 6: Safety Stock / Reorder Point / Stockout Risk ----------

CREATE VIEW vw_sku_safety_stock AS
SELECT
    sku,
    AVG(z_score)                                                      AS avg_z,
    STDDEV_SAMP(actual_demand)                                        AS stdev_monthly_demand,
    AVG(lead_time_days)                                               AS avg_lead_time,
    AVG(z_score) * (STDDEV_SAMP(actual_demand) / SQRT(30))
        * SQRT(AVG(lead_time_days))                                   AS avg_safety_stock,
    AVG(daily_demand)                                                 AS avg_daily_demand,
    (AVG(daily_demand) * AVG(lead_time_days))
        + AVG(z_score) * (STDDEV_SAMP(actual_demand) / SQRT(30))
        * SQRT(AVG(lead_time_days))                                   AS avg_reorder_point
FROM vw_fact_all
GROUP BY sku;

CREATE VIEW vw_stockout_risk AS
SELECT
    f.sku,
    f.report_date,
    f.avg_inventory,
    ROUND(r.avg_reorder_point, 0) AS reorder_point,
    CASE WHEN f.avg_inventory < r.avg_reorder_point THEN 'AT RISK' ELSE 'OK' END AS risk_flag
FROM vw_fact_all f
JOIN vw_sku_safety_stock r ON r.sku = f.sku;

-- ---------- STEP 7: YoY growth & forecast bias (ad-hoc queries, not views) ----------

-- YoY demand / COGS growth
WITH yearly AS (
    SELECT sku, year,
           SUM(actual_demand) AS yearly_demand,
           SUM(cogs)          AS yearly_cogs
    FROM vw_fact_all
    GROUP BY sku, year
)
SELECT
    sku, year, yearly_demand, yearly_cogs,
    LAG(yearly_demand) OVER (PARTITION BY sku ORDER BY year) AS prev_year_demand,
    ROUND(
        (yearly_demand - LAG(yearly_demand) OVER (PARTITION BY sku ORDER BY year))::numeric
        / NULLIF(LAG(yearly_demand) OVER (PARTITION BY sku ORDER BY year), 0) * 100, 2
    ) AS yoy_demand_growth_pct
FROM yearly
ORDER BY sku, year;

-- Forecast bias (running average of forecast error)
SELECT
    sku, report_date,
    forecast_demand - actual_demand AS forecast_error,
    ROUND(AVG(forecast_demand - actual_demand) OVER (
        PARTITION BY sku ORDER BY report_date
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
    ), 2) AS running_avg_bias
FROM vw_fact_all
ORDER BY sku, report_date;

-- ---------- STEP 8: ABC classification (Pareto) ----------

WITH sku_cogs AS (
    SELECT sku, SUM(cogs) AS total_cogs
    FROM vw_fact_all
    GROUP BY sku
),
ranked AS (
    SELECT
        sku, total_cogs,
        SUM(total_cogs) OVER (ORDER BY total_cogs DESC) AS running_total,
        SUM(total_cogs) OVER ()                          AS grand_total
    FROM sku_cogs
)
SELECT
    sku, total_cogs,
    ROUND(running_total / grand_total * 100, 2) AS cumulative_pct,
    CASE
        WHEN running_total / grand_total <= 0.80 THEN 'A'
        WHEN running_total / grand_total <= 0.95 THEN 'B'
        ELSE 'C'
    END AS abc_class
FROM ranked
ORDER BY total_cogs DESC;

-- ---------- STEP 9: Inventory health quadrant ----------

WITH sku_metrics AS (
    SELECT
        sku,
        (SUM(demand_fulfilled)::numeric / NULLIF(SUM(total_demand), 0)) * 100 AS fill_rate,
        AVG(cogs) / NULLIF(AVG(avg_inventory), 0)                              AS inventory_turnover
    FROM vw_fact_all
    GROUP BY sku
),
medians AS (
    SELECT
        PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY fill_rate)         AS med_fill,
        PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY inventory_turnover) AS med_turnover
    FROM sku_metrics
)
SELECT
    m.sku, m.fill_rate, m.inventory_turnover,
    CASE
        WHEN m.fill_rate >= med.med_fill AND m.inventory_turnover >= med.med_turnover THEN 'Fast-moving & well-stocked'
        WHEN m.fill_rate <  med.med_fill AND m.inventory_turnover >= med.med_turnover THEN 'High-demand & understocked'
        WHEN m.fill_rate >= med.med_fill AND m.inventory_turnover <  med.med_turnover THEN 'Overstocked / slow-moving'
        ELSE 'At-risk (low fill, low turnover)'
    END AS quadrant
FROM sku_metrics m
CROSS JOIN medians med;

-- ---------- STEP 10: Seasonality index ----------

WITH monthly_avg AS (
    SELECT sku, EXTRACT(MONTH FROM report_date) AS month_num,
           AVG(actual_demand) AS avg_month_demand
    FROM vw_fact_all
    GROUP BY sku, EXTRACT(MONTH FROM report_date)
),
yearly_avg AS (
    SELECT sku, AVG(actual_demand) AS avg_overall_demand
    FROM vw_fact_all
    GROUP BY sku
)
SELECT
    m.sku, m.month_num,
    ROUND((m.avg_month_demand / y.avg_overall_demand)::numeric, 2) AS seasonality_index
FROM monthly_avg m
JOIN yearly_avg y ON y.sku = m.sku
ORDER BY m.sku, m.month_num;

-- ---------- STEP 11: Supplier reliability scorecard ----------

WITH reliability AS (
    SELECT
        sku,
        (SUM(on_time_deliveries)::numeric / NULLIF(SUM(total_deliveries), 0)) * 100 AS on_time_pct,
        (SUM(stockouts)::numeric / NULLIF(SUM(total_demand), 0)) * 100              AS stockout_pct
    FROM vw_fact_all
    GROUP BY sku
)
SELECT
    sku, ROUND(on_time_pct, 2) AS on_time_pct, ROUND(stockout_pct, 2) AS stockout_pct,
    NTILE(4) OVER (ORDER BY on_time_pct DESC, stockout_pct ASC) AS reliability_quartile
FROM reliability
ORDER BY reliability_quartile, on_time_pct DESC;

-- ---------- STEP 12: Anomaly detection ----------

WITH sku_stats AS (
    SELECT sku, AVG(actual_demand) AS mean_demand, STDDEV_SAMP(actual_demand) AS sd_demand
    FROM vw_fact_all
    GROUP BY sku
)
SELECT
    f.sku, f.report_date, f.actual_demand,
    ROUND(s.mean_demand, 1) AS sku_mean_demand,
    ROUND(((f.actual_demand - s.mean_demand) / NULLIF(s.sd_demand, 0))::numeric, 2) AS z_deviation
FROM vw_fact_all f
JOIN sku_stats s ON s.sku = f.sku
WHERE ABS((f.actual_demand - s.mean_demand) / NULLIF(s.sd_demand, 0)) > 2
ORDER BY z_deviation DESC;

-- ---------- STEP 13: What-if stored function ----------

CREATE OR REPLACE FUNCTION calc_reorder_point(p_sku TEXT, p_lead_time INT, p_z NUMERIC)
RETURNS NUMERIC AS $$
DECLARE
    v_avg_daily_demand NUMERIC;
    v_stdev_monthly     NUMERIC;
    v_safety_stock       NUMERIC;
    v_reorder_point       NUMERIC;
BEGIN
    SELECT AVG(daily_demand), STDDEV_SAMP(actual_demand)
    INTO v_avg_daily_demand, v_stdev_monthly
    FROM vw_fact_all
    WHERE sku = p_sku;

    IF v_avg_daily_demand IS NULL THEN
        RAISE EXCEPTION 'Unknown SKU: %', p_sku;
    END IF;

    v_safety_stock := p_z * (v_stdev_monthly / SQRT(30)) * SQRT(p_lead_time);
    v_reorder_point := (v_avg_daily_demand * p_lead_time) + v_safety_stock;

    RETURN ROUND(v_reorder_point, 2);
END;
$$ LANGUAGE plpgsql;

-- Example: SELECT calc_reorder_point('SKU-101', 21, 2.33);

-- ---------- STEP 14: Power BI semantic view ----------

CREATE VIEW vw_sku_dashboard_summary AS
SELECT
    d.sku, d.product_name, d.category,
    ss.avg_z, ss.avg_safety_stock, ss.avg_reorder_point, ss.avg_daily_demand,
    rel.on_time_pct, rel.stockout_pct,
    hm.fill_rate, hm.inventory_turnover
FROM dim_sku d
JOIN vw_sku_safety_stock ss ON ss.sku = d.sku
JOIN (
    SELECT sku,
           (SUM(on_time_deliveries)::numeric / NULLIF(SUM(total_deliveries), 0)) * 100 AS on_time_pct,
           (SUM(stockouts)::numeric / NULLIF(SUM(total_demand), 0)) * 100              AS stockout_pct
    FROM vw_fact_all GROUP BY sku
) rel ON rel.sku = d.sku
JOIN (
    SELECT sku,
           (SUM(demand_fulfilled)::numeric / NULLIF(SUM(total_demand), 0)) * 100 AS fill_rate,
           AVG(cogs) / NULLIF(AVG(avg_inventory), 0)                              AS inventory_turnover
    FROM vw_fact_all GROUP BY sku
) hm ON hm.sku = d.sku;
