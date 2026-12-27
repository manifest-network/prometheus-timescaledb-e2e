-- Deterministic future buckets avoid interference from the live fixture feed.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap;
SELECT plan(5);

INSERT INTO internal.prometheus_remote_write_tag (tag_id, supply)
VALUES (910001, '1000'), (910002, NULL), (910003, '0');

INSERT INTO internal.prometheus_remote_write (time, tag_id, name, schema, value)
SELECT date_trunc('minute', now()) + INTERVAL '1 day' + step * INTERVAL '1 minute',
       tag_id, name, schema, value
FROM (VALUES
    (0, 910001, 'manifest_tokenomics_total_supply', 'testnet', 1),
    (0, 910002, 'talib_mfx_power_conversion',      'common',  2),
    (1, 910001, 'manifest_tokenomics_total_supply', 'testnet', 1),
    (2, 910001, 'manifest_tokenomics_total_supply', 'testnet', 1),
    (2, 910002, 'talib_mfx_power_conversion',      'common',  0),
    (3, 910003, 'manifest_tokenomics_total_supply', 'testnet', 1),
    (3, 910002, 'talib_mfx_power_conversion',      'common',  3),
    (4, 910001, 'manifest_tokenomics_total_supply', 'testnet', 1),
    (4, 910002, 'talib_mfx_power_conversion',      'common',  4),
    (5, 910002, 'locked_tokens',                   'testnet', 5),
    (5, 910002, 'talib_mfx_power_conversion',      'common',  4)
) AS samples(step, tag_id, name, schema, value);

CREATE TEMP VIEW fdv_samples AS
SELECT "timestamp", value::numeric FROM api.get_agg_fdv(
    'testnet', '1 minute', date_trunc('minute', now()) + INTERVAL '1 day',
    date_trunc('minute', now()) + INTERVAL '1 day 6 minutes'
);
CREATE TEMP VIEW cap_samples AS
SELECT "timestamp", value::numeric FROM api.get_agg_market_cap(
    'testnet', '1 minute', date_trunc('minute', now()) + INTERVAL '1 day',
    date_trunc('minute', now()) + INTERVAL '1 day 6 minutes'
);

SELECT is(
    (SELECT array_agg(value ORDER BY "timestamp") FROM fdv_samples),
    ARRAY[2000, NULL, 0, 0, 4000]::numeric[],
    'FDV distinguishes a missing rate, a zero rate, zero supply and recovery'
);
SELECT is(
    (SELECT array_agg(value ORDER BY "timestamp") FROM cap_samples),
    ARRAY[2000, NULL, 0, 0, 4000, NULL]::numeric[],
    'Market cap also stays unknown when a deduction exists without total supply'
);
SELECT is(
    (SELECT "timestamp" FROM fdv_samples WHERE value IS NULL),
    date_trunc('minute', now()) + INTERVAL '1 day 1 minute',
    'The unavailable FDV bucket keeps its timestamp'
);
SELECT is(
    (SELECT min("timestamp") FROM cap_samples WHERE value IS NULL),
    date_trunc('minute', now()) + INTERVAL '1 day 1 minute',
    'The unavailable market cap bucket keeps its timestamp'
);
SELECT is(
    (SELECT value::numeric FROM api.get_agg_fdv(
        'testnet', '1 hour', date_trunc('minute', now()) + INTERVAL '1 day',
        date_trunc('minute', now()) + INTERVAL '1 day 1 minute'
    )),
    2000::numeric,
    'Wider buckets still use the available conversion within the requested range'
);

SELECT * FROM finish();
ROLLBACK;
