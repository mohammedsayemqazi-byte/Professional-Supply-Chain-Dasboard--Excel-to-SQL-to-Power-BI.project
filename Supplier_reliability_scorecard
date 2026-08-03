--Rank every SKU by delivery reliability and stockout frequency, then bucket into quartiles--
Create view view_supplier_reliability_index as
   With supplier_reliability as (
    Select sku,
        (sum(on_time_delivery)::numeric/Nullif(sum(total_deliveries),0)) * 100       as on_time_percentage,
        (sum(number_of_stockouts)::numeric/Nullif(sum(total_demand),0)) * 100          as stockout_percentage
    From view_fact_all
    GROUP BY sku
)
Select
    sku, 
    Round(on_time_percentage,2)       as on_time_percentage,
    Round(stockout_percentage,2)      as stockout_percentage,
    NTILE (4) over (order by on_time_percentage desc, stockout_percentage asc) as reliability_quartile
From supplier_reliability
Order by reliability_quartile, on_time_percentage desc;

-- NTILE(4) OVER (ORDER BY on_time_pct DESC, stockout_pct ASC) AS reliability_quartile--
