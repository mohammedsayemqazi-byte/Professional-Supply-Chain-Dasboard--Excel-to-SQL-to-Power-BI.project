Select 
    column_name, 
    data_type, 
    ordinal_position
from 
    Information_schema.columns
Where 
    table_name = 'dim_sku';

Select * from dim_sku;

Select column_name, data_type, ordinal_position
 from information_schema.columns
 where table_name = 'dim_sku'