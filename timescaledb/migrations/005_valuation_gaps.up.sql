-- Keep the timestamp when the conversion feed is unavailable. PostgreSQL
-- propagates NULL through the product but preserves a measured zero.
-- Keep the existing treatment of optional deductions and the LEFT JOIN.
CREATE OR REPLACE FUNCTION api.get_agg_fdv(
    p_schema TEXT,
    p_interval INTERVAL,
    p_from TIMESTAMPTZ,
    p_to TIMESTAMPTZ
)
RETURNS TABLE("timestamp" TIMESTAMPTZ, "value" TEXT) AS $$
    SELECT
        ts.bucket AS "timestamp",
        (ts.total_supply * pc.power_conversion)::TEXT AS "value"
    FROM (
        SELECT
            time_bucket(p_interval, bucket) AS bucket,
            MAX(value::NUMERIC) AS total_supply
        FROM internal.cagg_calculated_metric
        WHERE schema = p_schema
          AND name = 'manifest_tokenomics_total_supply'
          AND bucket >= p_from
          AND bucket < p_to
        GROUP BY time_bucket(p_interval, bucket)
    ) ts
    LEFT JOIN (
        SELECT
            time_bucket(p_interval, bucket) AS bucket,
            MAX(value::NUMERIC) AS power_conversion
        FROM internal.cagg_calculated_metric
        WHERE name = 'talib_mfx_power_conversion'
          AND bucket >= p_from
          AND bucket < p_to
        GROUP BY time_bucket(p_interval, bucket)
    ) pc ON ts.bucket = pc.bucket
    ORDER BY "timestamp" ASC;
$$ LANGUAGE sql STABLE
SECURITY DEFINER
STRICT
SET search_path = internal, public, pg_temp;

CREATE OR REPLACE FUNCTION api.get_agg_market_cap(
    p_schema TEXT,
    p_interval INTERVAL,
    p_from TIMESTAMPTZ,
    p_to TIMESTAMPTZ
)
RETURNS TABLE("timestamp" TIMESTAMPTZ, "value" TEXT) AS $$
    SELECT
        ts.bucket AS "timestamp",
        ((
            ts.total_supply
            - COALESCE(ts.excluded_supply, 0)
            - COALESCE(ts.locked_tokens, 0)
            - COALESCE(ts.locked_fees, 0)
        ) * pc.power_conversion)::TEXT AS "value"
    FROM (
        SELECT
            time_bucket(p_interval, bucket) AS bucket,
            MAX(CASE WHEN name = 'manifest_tokenomics_total_supply' THEN value::NUMERIC END) AS total_supply,
            MAX(CASE WHEN name = 'manifest_tokenomics_excluded_supply' THEN value::NUMERIC END) AS excluded_supply,
            MAX(CASE WHEN name = 'locked_tokens' THEN value::NUMERIC END) AS locked_tokens,
            MAX(CASE WHEN name = 'locked_fees' THEN value::NUMERIC END) AS locked_fees
        FROM internal.cagg_calculated_metric
        WHERE schema = p_schema
          AND name IN (
            'manifest_tokenomics_total_supply',
            'manifest_tokenomics_excluded_supply',
            'locked_tokens',
            'locked_fees'
          )
          AND bucket >= p_from
          AND bucket < p_to
        GROUP BY time_bucket(p_interval, bucket)
    ) ts
    LEFT JOIN (
        SELECT
            time_bucket(p_interval, bucket) AS bucket,
            MAX(value::NUMERIC) AS power_conversion
        FROM internal.cagg_calculated_metric
        WHERE name = 'talib_mfx_power_conversion'
          AND bucket >= p_from
          AND bucket < p_to
        GROUP BY time_bucket(p_interval, bucket)
    ) pc ON ts.bucket = pc.bucket
    ORDER BY "timestamp" ASC;
$$ LANGUAGE sql STABLE
SECURITY DEFINER
STRICT
SET search_path = internal, public, pg_temp;
