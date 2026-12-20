<#
.SYNOPSIS
    Registers the reviewed CSV of Export-MobileApplications.ps1 in the customer service. One-time migration tool.

.DESCRIPTION
    Sends POST api/v1/mobile-application for every row whose "Import" is yes.
    The whole file is checked before the first request. Applications that already exist are skipped and never
    changed, so the script can be run again after a partial failure.
    Use -WhatIf to see what would be created; it only reads from the service.
    See PLAN_APPS_MIGRATION_AND_BUILD.md, section 1.

.EXAMPLE
    ./tools/apps_migration/Import-MobileApplications.ps1 -BaseUrl http://customer.example -UserId 1 -WhatIf
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    # Address of the customer service, without /api/v1.
    [Parameter(Mandatory)] [uri] $BaseUrl,
    # Stored as the creator of the applications.
    [Parameter(Mandatory)] [ValidateRange(1, [long]::MaxValue)] [long] $UserId,
    [string] $CsvPath = (Join-Path $PSScriptRoot '../../out/apps_migration/mobile-applications.csv')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# Same rules as the customer service, which checks them again.
$appPackageMaxLength = 150
$titleMaxLength = 200
$packagePatterns = @{
    Android = '^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z][A-Za-z0-9_]*)+$'
    Ios     = '^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$'
}
$types = 'Teacher', 'Student', 'Parent'
$pageSize = 100

if (-not $BaseUrl.IsAbsoluteUri -or $BaseUrl.Scheme -notin 'http', 'https') {
    throw 'BaseUrl must be an absolute http or https address.'
}

# --- Read and check the file ---
$rows = @(Import-Csv -LiteralPath $CsvPath -Encoding UTF8)
if (-not $rows) { throw "The file has no rows: $CsvPath" }
$columns = $rows[0].PSObject.Properties.Name
$missing = @('Import', 'AppPackage', 'Title', 'Type', 'Platform' | Where-Object { $_ -notin $columns })
if ($missing) { throw "Missing columns: $($missing -join ', '). Save the file as comma-separated CSV UTF-8." }

$problems = @()
$accepted = @()
$seen = New-Object 'System.Collections.Generic.HashSet[string]'
for ($i = 0; $i -lt $rows.Count; $i++) {
    $row = $rows[$i]
    $import = "$($row.Import)".Trim()
    if ($import -in 'no', 'fix') { continue }

    $package = "$($row.AppPackage)".Trim()
    $title = "$($row.Title)".Trim()
    $platform = "$($row.Platform)".Trim()
    $type = "$($row.Type)".Trim()
    $found = @()
    if ($import -ne 'yes') { $found += "Import must be yes, no or fix, not '$import'" }
    if ($type -cnotin $types) { $found += "unknown type '$type'" }
    if (-not $packagePatterns.ContainsKey($platform)) { $found += "unknown platform '$platform'" }
    elseif ($package -cnotmatch $packagePatterns[$platform] -or $package.Length -gt $appPackageMaxLength) {
        $found += 'invalid package'
    }
    if (-not $title -or $title.Length -gt $titleMaxLength) { $found += 'title is empty or too long' }
    # A character that an editor could not save becomes "?" or U+FFFD.
    if ($title -match '\?\?|\uFFFD') { $found += 'title looks damaged; save the file as CSV UTF-8' }
    if (-not $seen.Add("$platform $package")) { $found += 'duplicate package on the same platform' }

    if ($found) { $problems += "row $($i + 2): $package - $($found -join '; ')" }
    else { $accepted += [pscustomobject] @{ AppPackage = $package; Title = $title; Type = $type; Platform = $platform } }
}
if ($problems) {
    $problems | ForEach-Object { Write-Warning $_ }
    throw "$($problems.Count) row(s) must be corrected. Nothing was sent."
}
$fixCount = @($rows | Where-Object { "$($_.Import)".Trim() -eq 'fix' }).Count
if ($fixCount) { Write-Warning "$fixCount row(s) are still marked fix and will not be imported." }

# --- Talk to the service ---
Add-Type -AssemblyName System.Net.Http
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
$endpoint = $BaseUrl.AbsoluteUri.TrimEnd('/') + '/api/v1/mobile-application'
$client = New-Object System.Net.Http.HttpClient
$client.Timeout = [TimeSpan]::FromSeconds(30)

function Invoke-Service([string] $Method, [string] $Uri, $Body) {
    $request = New-Object System.Net.Http.HttpRequestMessage ([System.Net.Http.HttpMethod]::new($Method)), $Uri
    if ($null -ne $Body) {
        $json = $Body | ConvertTo-Json -Compress
        $request.Content = New-Object System.Net.Http.StringContent $json, ([Text.Encoding]::UTF8), 'application/json'
    }
    $response = $client.SendAsync($request).GetAwaiter().GetResult()
    $text = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult()
    $result = try { $text | ConvertFrom-Json } catch { $null }
    $success = $response.IsSuccessStatusCode -and $result -and
        $result.PSObject.Properties['isSuccess'] -and $result.isSuccess
    [pscustomobject] @{ Status = [int] $response.StatusCode; Success = [bool] $success; Result = $result; Text = $text }
}

$created = 0; $skipped = 0; $failures = @()
try {
    $existing = New-Object 'System.Collections.Generic.Dictionary[string,string]'
    $page = 1
    do {
        $answer = Invoke-Service GET "$endpoint`?pageNumber=$page&pageSize=$pageSize"
        if (-not $answer.Success) { throw "Reading the existing applications failed with status $($answer.Status)." }
        foreach ($item in $answer.Result.data.data) { $existing["$($item.platform) $($item.appPackage)"] = $item.title }
        $page++
    } while ($answer.Result.data.hasNextPage)

    foreach ($application in $accepted) {
        $key = "$($application.Platform) $($application.AppPackage)"
        if ($existing.ContainsKey($key)) {
            $skipped++
            if ($existing[$key] -cne $application.Title) {
                Write-Warning "$key already exists with another title and was not changed."
            }
            continue
        }
        if (-not $PSCmdlet.ShouldProcess("$key on $($BaseUrl.Authority)", 'Create mobile application')) { continue }

        $answer = Invoke-Service POST $endpoint ([ordered] @{
                creatorUserId = $UserId
                appPackage    = $application.AppPackage
                title         = $application.Title
                type          = $application.Type
                platform      = $application.Platform
            })
        if ($answer.Success) { $created++; continue }

        $failures += "$key - status $($answer.Status): $($answer.Text)"
        # A refused row does not affect the others, but a server error will probably repeat.
        if ($answer.Status -ge 500) { break }
    }
}
finally {
    $client.Dispose()
    "Accepted rows: $($accepted.Count), created: $created, already existing: $skipped, failed: $($failures.Count)"
}

if ($failures) {
    $failures | ForEach-Object { Write-Warning $_ }
    throw "$($failures.Count) application(s) were not created. Correct the cause and run the script again."
}
