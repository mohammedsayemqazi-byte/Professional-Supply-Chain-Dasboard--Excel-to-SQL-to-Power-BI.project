-- This is the "SKU Overview" table for the Powe BI dashboard --

Create or replace view view_sku_dashboard_summary as
    Select 
        d.sku,
        ss.avg_zscore,
        ss.avg_safety_stock,
        ss.avg_reorder_point,
        ss.avg_daily_demand,
        ref1.on_time_percentage,
        ref1.stockout_percentage,
        ref2.fill_rate,
        ref2.Inventory_turnover
    FROM
        dim_sku  d
    Join 
        view_safety_stock_per_sku ss
    on ss.sku=d.sku
    Join( 
        Select sku,
            (sum(on_time_delivery)::numeric/Nullif(sum(total_deliveries),0)) * 100 as on_time_percentage,
            (sum(number_of_stockouts)::numeric/nullif(sum(total_demand),0)) * 100 as stockout_percentage
        From view_fact_all 
        Group by view_fact_all.sku )
            ref1 on ref1.sku = d.sku
    Join (
        Select sku,
            (sum(demand_fulfilled)::numeric/nullif(sum(total_demand),0)) * 100   as fill_rate,
            avg(cogs)/nullif(avg(average_inventory),0)                           as Inventory_turnover
            From view_fact_all
            Group by View_fact_all.sku)
                ref2 on ref2.sku = d.sku;
  
  select * from view_sku_dashboard_summary;