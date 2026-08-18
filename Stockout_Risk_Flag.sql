-- Compare each month's actual inventory against that SKU's reorder point to flag danger months-- 

create View View_Stockout_Risk as 
    (Select fa.sku,
        fa.full_date,
        fa.average_inventory as avg_inventory,
         Round(ssps.avg_Reorder_point::Numeric,0 ) as Reorder_point,
         Case WHEN fa.average_inventory < ssps.avg_Reorder_point THEN 'At Risk' 
            Else 'All Good'
                End as stockout_flag
    From view_fact_all as fa
    JOIN view_safety_stock_per_sku as ssps
    On ssps.sku = fa.sku) ;

    select distinct(stockout_flag) from View_Stockout_Risk