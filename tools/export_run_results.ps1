param(
    [Parameter(Mandatory)][datetimeoffset]$CaptureStart,
    [Parameter(Mandatory)][datetimeoffset]$CaptureEnd,
    [ValidateSet('transit_graded', 'transit_rehearsal', 'transit')][string]$Database = 'transit_graded'
)

$ErrorActionPreference = 'Stop'
if ($CaptureEnd -le $CaptureStart) { throw 'CaptureEnd must be later than CaptureStart.' }

function Export-Query {
    param([string]$Sql, [string]$File, [string[]]$Variables = @())

    $csv = $Sql | docker compose exec -T db psql -X -q --csv -v ON_ERROR_STOP=1 -U student -d $Database @Variables
    if ($LASTEXITCODE -ne 0) { throw "Could not export $File." }
    $csv | Set-Content -Encoding utf8 (Join-Path $outputPath $File)
}

Push-Location (Join-Path $PSScriptRoot '..')
try {
    $readinessQuery = 'SELECT EXISTS (SELECT 1 FROM raw.position) AND EXISTS (SELECT 1 FROM raw.sim_status) AND EXISTS (SELECT 1 FROM ref.bus_plan);'
    $ready = docker compose exec -T db psql -X -At -v ON_ERROR_STOP=1 -U student -d $Database -c $readinessQuery
    if ($LASTEXITCODE -ne 0 -or $ready -ne 't') {
        throw 'Load bus assignments and capture at least one position and status snapshot before exporting.'
    }

    $sqlFiles = @(
        'sql/ddl/05_reference_model.sql'
        'sql/transform/02_load_reference_model.sql'
        'sql/ddl/06_position_quality.sql'
        'sql/transform/03_clean_positions.sql'
        'sql/ddl/07_bus_trajectories.sql'
        'sql/transform/04_build_trajectories.sql'
        'sql/ddl/08_zone_visits.sql'
        'sql/transform/05_build_zone_visits.sql'
        'sql/analytics/02_bus_and_plan_speed.sql'
    )
    foreach ($file in $sqlFiles) {
        Get-Content -Raw $file |
            docker compose exec -T db psql -X -q -v ON_ERROR_STOP=1 -U student -d $Database
        if ($LASTEXITCODE -ne 0) { throw "Could not apply $file." }
    }

    $outputPath = Join-Path (Get-Location).Path "logs/$Database-results"
    New-Item -ItemType Directory -Force $outputPath | Out-Null
    $start = $CaptureStart.ToString('o', [Globalization.CultureInfo]::InvariantCulture)
    $end = $CaptureEnd.ToString('o', [Globalization.CultureInfo]::InvariantCulture)
    $captureVariables = @('-v', "capture_start=$start", '-v', "capture_end=$end")
    $rateSql = Get-Content -Raw 'sql/analytics/01_ingestion_rate.sql'
    Export-Query $rateSql 'ingestion-rate.csv' $captureVariables
    Export-Query (Get-Content -Raw 'sql/analytics/04_capture_coverage.sql') 'capture-coverage.csv' $captureVariables
    Export-Query 'SELECT * FROM raw.load_audit ORDER BY batch_id;' 'load-audit.csv'
    Export-Query 'SELECT * FROM dq.summary ORDER BY ingest_hour, reason;' 'quality-summary.csv'
    Export-Query 'SELECT * FROM mob.bus_speed ORDER BY run_no, b_id;' 'bus-speed.csv'
    Export-Query 'SELECT * FROM mob.plan_speed ORDER BY run_no, avg_kmh NULLS LAST, plan_id;' 'plan-speed.csv'
    Export-Query 'SELECT * FROM mob.slowest_plan_speed ORDER BY run_no, speed_rank;' 'slowest-plans.csv'
    Export-Query (Get-Content -Raw 'sql/analytics/03_index_benchmark.sql') 'index-benchmark.csv'

    Write-Output "Results exported to $outputPath"
}
finally {
    Pop-Location
}
