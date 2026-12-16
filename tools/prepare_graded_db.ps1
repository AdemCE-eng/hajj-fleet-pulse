param(
    [ValidateSet('transit_graded', 'transit_rehearsal')][string]$Database = 'transit_graded'
)

$ErrorActionPreference = 'Stop'

Push-Location (Join-Path $PSScriptRoot '..')
try {
    @'
SELECT format('CREATE DATABASE %I', :'database')
WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = :'database')
\gexec
'@ | docker compose exec -T db psql -X -v ON_ERROR_STOP=1 -v "database=$Database" -U student -d postgres
    if ($LASTEXITCODE -ne 0) { throw "Could not create $Database." }

    $sqlFiles = @(
        'sql/00-init.sql'
        'sql/ddl/01_raw_positions.sql'
        'sql/ddl/02_sim_status.sql'
        'sql/ddl/03_reference_sources.sql'
        'sql/ddl/04_bus_plan.sql'
        'sql/transform/01_load_reference_sources.sql'
    )
    foreach ($file in $sqlFiles) {
        Get-Content -Raw $file |
            docker compose exec -T db psql -X -v ON_ERROR_STOP=1 -U student -d $Database
        if ($LASTEXITCODE -ne 0) { throw "Could not apply $file." }
    }
}
finally {
    Pop-Location
}
