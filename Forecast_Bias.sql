-- Forecast bias calc--
-- Calculating average of forecast error per Sku group--
Create view view_Forecast_error as 
Select 
    sku,
    Full_date,
    forecast_demand - actual_demand as forecast_error,
    Round(avg(forecast_demand - actual_demand) over (partition by sku order by Full_date 
                                                                                        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW),2) 
                                                                                                                as running_avg_bias
From 
    view_fact_all 
Order by sku,full_date;

Select 
    sku,
    Full_date,
    running_avg_bias
From 
    view_Forecast_error

