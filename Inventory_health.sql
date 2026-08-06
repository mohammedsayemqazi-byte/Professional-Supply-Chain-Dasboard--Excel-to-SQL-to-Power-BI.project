Create View view_Inventory_condition as
With sku_metrics as (
    Select sku, year,
        (sum(demand_fulfilled)::numeric/Nullif(sum(total_demand),0)) * 100   as Fill_rate,
        Avg(cogs)/Nullif(avg(average_inventory),0)                               as Inventory_turnover
    From   
        view_fact_all
    Group by sku,year
),
 Median_metrics as (
    Select 
        percentile_cont(0.5) within group (order by fill_rate)                 as med_fill_rate,
        percentile_cont(0.5) within group (order by inventory_turnover)        as med_inventory_turnover
    From sku_metrics
 )
 Select 
    sm.sku,
    sm.year,
    Round(sm.Fill_rate::numeric,2)                   as fill_rate,
    Round(sm.Inventory_turnover::numeric,2)          as inventory_turnover,
    Round(mm.med_fill_rate::numeric,2)               as benchmark_fill_rate,
    Round(mm.med_inventory_turnover::numeric,2)          as benchmark_inventory_turnover,
    Case 
        WHEN sm.fill_rate >= mm.med_fill_rate and sm.Inventory_turnover >= mm.med_inventory_turnover Then 'Healthy'
        When sm.fill_rate < mm.med_fill_rate and sm.Inventory_turnover >= mm.med_inventory_turnover Then 'Understocked'
        When sm.fill_rate >= mm.med_fill_rate and sm.Inventory_turnover < mm.med_inventory_turnover Then 'Overstocked'
    Else 'At risk'
    End as Inventory_status
From
    sku_metrics sm
Cross Join
    Median_metrics mm;



