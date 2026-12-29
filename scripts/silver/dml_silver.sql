-- Drop and Create Stored Procedure
CREATE OR REPLACE PROCEDURE silver.load_silver()
LANGUAGE plpgsql		-- Procedural Language
AS $$		-- Start of the Stored Procedure, starts the procedure body
begin		-- Start the executable block inside the body, starts the executable block
	
	-- Inserting clean data in silver layer in crm_cust_info table
	/* CTE to handle the redundant customer id, order the customer id using window function (ROW_NUMBER())
	later on selecting only the latest date */
	truncate table silver.crm_cust_info;
	INSERT INTO silver.crm_cust_info (
	    cst_id,
	    cst_key,
	    cst_firstname,
	    cst_lastname,
	    cst_marital_status,
	    cst_gndr,
	    cst_create_date
	)
	WITH ranked_customers AS (
	    SELECT *,
	        ROW_NUMBER() OVER (PARTITION BY cst_id ORDER BY cst_create_date DESC) AS flag
	    FROM bronze.crm_cust_info
	)	
	SELECT
	    cst_id,
	    cst_key,
	    TRIM(cst_firstname),		-- Removing unwanted spaces
	    TRIM(cst_lastname),			-- Removing unwanted spaces
	    CASE UPPER(TRIM(cst_marital_status))		-- Data standardisation
	        WHEN 'M' THEN 'Married'
	        WHEN 'S' THEN 'Single'
	        ELSE 'n/a'
	    END,
	    CASE UPPER(TRIM(cst_gndr))		-- Data standardisation
	        WHEN 'M' THEN 'Male'
	        WHEN 'F' THEN 'Female'
	        ELSE 'n/a'
	    END,
	    cst_create_date
	FROM ranked_customers
	WHERE flag = 1;		
	
	
	-- Insertin clean data in silver layer in crm_prd_info table
	truncate table silver.crm_prd_info;
	insert into silver.crm_prd_info (
		prd_id,
		cat_id,
		prd_key,
		prd_nm,
		prd_cost,
		prd_line,
		prd_start_dt,
		prd_end_dt 
	)
	select 
		prd_id,
		replace(substring(prd_key,1, 5), '-', '_') as cat_id,		-- Data Enrichment and Standardisation, extra category id
		substring(prd_key,7, length(prd_key)) as prd_key,			-- Data Enrichment and Standardisation, extra product key 
		prd_nm,
		COALESCE(prd_cost, 0) as prd_cost,		-- Handling NULL
		case upper(trim(prd_line))		-- Data Standardisation, map product line codes to descriptive values
			when 'M' then 'Mountain'
			when 'R' then 'Road'
			when 'S' then 'Other Sales'
			when 'T' then 'Touring'
			else 'n/a'
		end as prd_line,
		cast(prd_start_dt as date),		-- Data Transformation, type casting
		cast(lead(prd_start_dt) OVER(partition by prd_key order by prd_start_dt) as date) -1 as prd_end_dt		-- Data Enrichment, calculate end date as the start of next date
	from bronze.crm_prd_info;
	
	
	
	
	-- Inserting clean data in silver layer in silver.crm_sales_details
	truncate table silver.crm_sales_details;
	insert into silver.crm_sales_details (
		sls_ord_num,
		sls_prd_key,
		sls_cust_id,
		sls_order_dt,
		sls_ship_dt,
		sls_due_dt,
		sls_sales,
		sls_quantity,
		sls_price
	)
	select 
		sls_ord_num,
		sls_prd_key,
		sls_cust_id,
		case 
			when sls_order_dt = 0 or length(cast(sls_order_dt as text)) != 8 then null		-- Transformation, handling invalid data.
			else cast(cast(sls_order_dt as text) as date)		-- PostgreSQL does not allow direct conversion from INTEGER to DATE. Type Casting
		end as sls_order_dt,
		case 
			when sls_ship_dt = 0 or length(cast(sls_ship_dt as text)) != 8 then null
			else cast(cast(sls_ship_dt as text) as date)		-- PostgreSQL does not allow direct conversion from INTEGER to DATE.
		end as sls_ship_dt,
		case 
			when sls_due_dt = 0 or length(cast(sls_due_dt as text)) != 8 then null
			else cast(cast(sls_due_dt as text) as date)		-- PostgreSQL does not allow direct conversion from INTEGER to DATE.
		end as sls_due_dt,
		case		-- Handling the missing and invalid data by deriving the data from alredy existing one.
			when sls_sales is null or sls_sales <= 0 or sls_sales != sls_quantity * abs(sls_price) then sls_quantity * abs(sls_price)	
			else sls_sales
		end as sls_sales,		-- Recalculates sales if original value is missing or incorrect. 
		sls_quantity,
		case		-- Handling invalid data, by deriving the data from alredy existing one.
			when sls_price is null or sls_price <= 0
			then sls_sales /  nullif(sls_quantity, 0)
			else sls_price		-- Dervive price if original value is invalid. 
		end as sls_price
	from bronze.crm_sales_details
	;
	
	-- Cleaning and inserting erp_cust_az12 table in silver layer
	truncate table silver.erp_cust_az12;
	insert into silver.erp_cust_az12 (
		cid,
		bdate,
		gen
	)
	select 
		case		-- Handle invalid value, remove NAS prefix if present
			when cid like 'NAS%' then substring(cid, 4, length(cid))
			else cid 
		end as cid,
		case		-- Handle invalid value, set future birthdates to NULL
			when bdate > CURRENT_DATE then null
			else bdate 
		end as bdate,
		case		-- Data normalization, mapping the codes to normal values
			when upper(trim(gen)) in ('F', 'FEMALE') then 'Female'
			when upper(trim(gen)) in ('M', 'MALE') then 'Male'
			else 'n/a' -- Normalize gender value and handle unknown cases
		end as gen
	from bronze.erp_cust_az12
	;
	
	
	-- Cleaning and inserting data in erp_loc_a101 table in silver layer
	truncate table silver.erp_loc_a101;
	insert into silver.erp_loc_a101(
		cid,
		cntry
	)
	select
		replace(cid,'-', '') cid,		-- Handled invalid values.
		case		-- Data normalisation, Normalise and Handle missing or blank country codes.
			when trim(upper(cntry)) in ('US', 'USA', 'UNITED STATES') then 'United States'
			when trim(upper(cntry)) in ('DE', 'GERMANY') then 'Germany'
			when trim(cntry) = ('') or cntry is null then 'n/a'
			else trim(cntry) 
		end as cntry	
	from bronze.erp_loc_a101;
	
	
	-- Cleaning and inserting data in erp_px_cat_g1v2 table in silver layer
	--print '>> Truncating Table: silver.erp_px_cat_g1v2'
	truncate table silver.erp_px_cat_g1v2;
	--print '>> Inserting Data Into: silver.erp_px_cat_g1v2'
	insert into silver.erp_px_cat_g1v2(
		id,
		cat,
		subcat,
		maintenance
	)
	select		-- Data is already clean, no transformation needed
		id,
		cat,
		subcat,
		maintenance
	from bronze.erp_px_cat_g1v2;

END;		-- Ends the executable block
$$;		-- Marks the end of the procedure definition


