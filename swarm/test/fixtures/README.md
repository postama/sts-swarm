# Tactical v4 fixture

`tactical_v4.json.gz` wraps the exported `schema.json` and
`parity_fixtures.json` under their basenames. It comes from CPU EXLA and Tactical
checkpoint `1e4aa395334a59245cd79e8def280999f6359a6144a6446faa8fbce7d6a15d6e`.
The test packs the exported combat frames and compares tensor dimensions and
all float32 and int32 bytes. Set `SPIRE_TACTICAL_BUNDLE` to check a fresh
`mix spire.export` bundle instead.
