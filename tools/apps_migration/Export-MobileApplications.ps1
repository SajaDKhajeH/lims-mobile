<#
.SYNOPSIS
    Exports the mobile applications of LimsUpdater to a CSV for review. One-time migration tool.

.DESCRIPTION
    Runs one SELECT and writes a local file; it changes nothing in any database.
    The connection string is read from an environment variable and is never printed.
    See PLAN_APPS_MIGRATION_AND_BUILD.md, section 1.

    Column "Import" tells the import step what to do with a row:
      yes   ready to import
      fix   correct the value named in "Issue", then change it to yes
      no    not imported; "Issue" gives the reason

.EXAMPLE
    ./tools/apps_migration/Export-MobileApplications.ps1
#>
[CmdletBinding()]
param(
    [string] $OutputPath = (Join-Path $PSScriptRoot '../../out/apps_migration/mobile-applications.csv'),
    [string] $ConnectionVariable = 'CS_LimsUpdater_SA',
    # Platforms to migrate. Applications of the other platforms are listed as "no".
    [ValidateSet('Android', 'Ios')] [string[]] $Platforms = 'Android',
    # Replaces an existing CSV. Without it a file that may hold manual corrections is kept.
    [switch] $Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Same limits as MobileApplicationConstants in the customer service.
$appPackageMaxLength = 150
$titleMaxLength = 200
$packagePatterns = @{
    Android = '^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z][A-Za-z0-9_]*)+$'
    Ios     = '^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$'
}
$platformNames = @{ 4 = 'Android'; 5 = 'Ios' }
$types = @{ 2 = 'Teacher'; 3 = 'Student'; 16 = 'Parent' }
$limsApplicationId = 1

$OutputPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputPath)
if ((Test-Path -LiteralPath $OutputPath) -and -not $Force) {
    throw "The file already exists and may hold manual corrections: $OutputPath. Use -Force to replace it."
}

$connectionString = 'Process', 'User', 'Machine' |
    ForEach-Object { [Environment]::GetEnvironmentVariable($ConnectionVariable, $_) } |
    Where-Object { $_ } |
    Select-Object -First 1
if (-not $connectionString) { throw "The environment variable $ConnectionVariable is not set." }

$query = @'
SELECT v.Id, v.AppPackageName, v.AppName, v.AppType, v.PlatformType, v.ApplicationID, v.DateOfDeleteFromStore,
       a.CustomerId
FROM Tbl_MobileVersion v
LEFT JOIN Tbl_Academy a ON a.A_ID = v.A_AcademyId
ORDER BY v.PlatformType, v.AppType, v.AppPackageName, v.Id
'@

$table = New-Object System.Data.DataTable
$connection = New-Object System.Data.SqlClient.SqlConnection $connectionString
try {
    $command = $connection.CreateCommand()
    $command.CommandText = $query
    $command.CommandTimeout = 60
    $connection.Open()
    $reader = $command.ExecuteReader()
    $table.Load($reader)
}
finally {
    $connection.Dispose()
}

function ConvertTo-Number($value) { if ($value -is [DBNull]) { $null } else { [int] $value } }

$rows = foreach ($source in $table.Rows) {
    $platformCode = ConvertTo-Number $source.PlatformType
    $typeCode = ConvertTo-Number $source.AppType
    $platform = if ($null -ne $platformCode) { $platformNames[$platformCode] }
    $type = if ($null -ne $typeCode) { $types[$typeCode] }
    $package = "$($source.AppPackageName)".Trim()
    $title = "$($source.AppName)".Trim()

    $excluded = @()
    if ((ConvertTo-Number $source.ApplicationID) -ne $limsApplicationId) { $excluded += 'not a LIMS application' }
    if (-not $type) { $excluded += "type $typeCode is not supported" }
    if (-not $platform) { $excluded += "platform $platformCode is not supported" }
    elseif ($platform -notin $Platforms) { $excluded += "$platform is not migrated now" }
    if ($source.DateOfDeleteFromStore -isnot [DBNull]) { $excluded += 'deleted from the store' }

    $invalid = @()
    if ($platform -and ($package -cnotmatch $packagePatterns[$platform] -or $package.Length -gt $appPackageMaxLength)) {
        $invalid += 'invalid package'
    }
    if (-not $title) { $invalid += 'title is empty' }
    elseif ($title.Length -gt $titleMaxLength) { $invalid += 'title is too long' }

    [pscustomobject] @{
        Import     = if ($excluded) { 'no' } elseif ($invalid) { 'fix' } else { 'yes' }
        AppPackage = $package
        Title      = $title
        Type       = $type
        Platform   = $platform
        Issue      = ($excluded + $invalid) -join '; '
        CustomerId = "$($source.CustomerId)"
        LegacyId   = $source.Id
    }
}
$rows = @($rows)

# Package + platform identifies an application, case-sensitively.
$rows | Where-Object Import -NE 'no' |
    Group-Object -Property AppPackage, Platform -CaseSensitive |
    Where-Object Count -GT 1 |
    ForEach-Object { $_.Group } |
    ForEach-Object {
        $_.Import = 'fix'
        $_.Issue = (@($_.Issue, 'duplicate package on the same platform') | Where-Object { $_ }) -join '; '
    }

# Rows that need a correction come first.
$importOrder = @{ fix = 0; yes = 1; no = 2 }
$rows = @($rows | Sort-Object { $importOrder[$_.Import] }, Platform, Type, AppPackage, LegacyId)

$folder = Split-Path -Parent $OutputPath
if (-not (Test-Path -LiteralPath $folder)) { New-Item -ItemType Directory -Path $folder | Out-Null }

# UTF-8 with BOM, so that Excel shows the Persian titles correctly.
# Windows PowerShell 5.1 starts the CSV with a #TYPE line.
$lines = [string[]] ($rows | ConvertTo-Csv | Where-Object { $_ -notlike '#TYPE *' })
[IO.File]::WriteAllLines($OutputPath, $lines, (New-Object System.Text.UTF8Encoding $true))

"Written: $OutputPath"
$rows | Group-Object Import, Platform | Sort-Object Name | Format-Table Count, Name -AutoSize | Out-String
$rows | Where-Object Issue | Group-Object Import, Issue | Sort-Object Name | Format-Table Count, Name -AutoSize | Out-String
