-- Shows the differene between the cuurent year demand and the previous year demand for each SKU, and calculates the YoY growth percentage. --
CREATE view view_yoy_growth_forecast AS
WITH yearly AS (
    SELECT
        sku,
        year,
        SUM(actual_demand) as yearly_demand,
        SUM(cogs) as yearly_cogs
    FROM view_fact_all
    GROUP BY sku, year
)
SELECT
    sku,
    year,
    yearly_demand,
    yearly_cogs,
    LAG(yearly_demand) OVER (PARTITION BY sku ORDER BY year) AS previous_year_demand,
    ROUND((yearly_demand - LAG(yearly_demand) OVER (PARTITION BY sku ORDER BY year))::numeric
        / NULLIF(LAG(yearly_demand) OVER (PARTITION BY sku ORDER BY year), 0) * 100,2) as yoy_demand_growth_pct
FROM yearly;


SELECT table_name, table_type
FROM information_schema.tables
WHERE table_schema = 'public' AND table_name LIKE '%yoy%';

select * from view_yoy_growth_forecast;
