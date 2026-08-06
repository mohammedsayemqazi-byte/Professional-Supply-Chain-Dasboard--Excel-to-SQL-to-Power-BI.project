--Flag any month where a SKU's demand deviates more than 2 standard deviations from its own mean.--
Create view view_demand_anomaly as
With sku_stats as (
    select sku,
        avg(actual_demand) as mean_demand,
        STDDEV_SAMP(actual_demand) as stddev_demand
    From view_fact_all
    GROUP BY sku
)
Select 
    fa.sku,
    fa.full_date,
    fa.actual_demand,
    Round(ss.mean_demand,1) as sku_mean_demand,
    Round(((fa.actual_demand - ss.mean_demand)/NULLIF(ss.stddev_demand,0))::numeric,2) as z_deviation
    From 
        view_fact_all  fa
    JOIN
        sku_stats  ss
    On ss.sku = fa.sku
    Where ABS((fa.actual_demand - ss.mean_demand)/NULLIF(ss.stddev_demand,0)) > 2
    ORDER BY z_deviation DESC;

