<#
.SYNOPSIS
    Counts the messages that failed on the onmicrosoft.com sending limit
    (550 5.7.236), by day. Read-only.

.DESCRIPTION
    Reads failed messages from message trace, then looks up the detail of each
    one and sorts it into one of these groups:

      Limit            the detail contains 5.7.236
      AutomaticReply   the detail contains RESOLVER.OOF, which Microsoft
                       describes as a normal log entry
      Other            any other reason
      LookupFailed     the detail could not be read
      NotChecked       more failures were found than MaxLookups allows

    Read Limit together with LookupFailed and NotChecked. A Limit of 0 proves
    nothing while either of the other two is above 0.

    Days are UTC days, because message trace returns UTC times. The current day
    is included and is partial. Message trace accepts 100 queries in 5 minutes,
    so the script slows down when there are more than 80 failures to look up. At
    that pace, 500 lookups take about 30 minutes. The limit covers all runs
    together, so wait 5 minutes before a second run if there were many failures.

    The script needs an open Exchange Online PowerShell session.

.PARAMETER Days
    Number of UTC days to read, today included. 1 to 10. The default is 2.

.PARAMETER RecipientAddress
    Optional. One or more external addresses that receive the forwards. Without
    it, the script reads every failed message in the tenant.

.PARAMETER MaxLookups
    The largest number of failures to look up. The default is 500.

.PARAMETER Detailed
    Returns one row for each failed message in place of the daily summary. The
    rows contain email addresses, so take care where you save them.

.EXAMPLE
    .\Get-OnmicrosoftLimitFailure.ps1 -Days 3 | Format-Table -AutoSize

.EXAMPLE
    .\Get-OnmicrosoftLimitFailure.ps1 -RecipientAddress 'cases@example.com' -Detailed
#>
[CmdletBinding()]
param(
    [ValidateRange(1, 10)][int]$Days = 2,
    [string[]]$RecipientAddress,
    [ValidateRange(1, 5000)][int]$MaxLookups = 500,
    [switch]$Detailed
)

if (-not (Get-Command Get-MessageTraceV2 -ErrorAction SilentlyContinue)) {
    throw 'Get-MessageTraceV2 is not available. Run Connect-ExchangeOnline first, with ExchangeOnlineManagement 3.7.0 or later and an account that can run message trace.'
}

$maxRows  = 5000
$now      = [datetime]::UtcNow
$firstDay = $now.Date.AddDays(1 - $Days)

$failures = @{}
for ($day = $firstDay; $day -lt $now; $day = $day.AddDays(1)) {
    $end = $day.AddDays(1)
    if ($end -gt $now) { $end = $now }

    $query = @{ Status = 'Failed'; StartDate = $day.ToLocalTime(); EndDate = $end.ToLocalTime(); ResultSize = $maxRows; ErrorAction = 'Stop' }
    if ($RecipientAddress) { $query.RecipientAddress = $RecipientAddress }

    $rows = @(Get-MessageTraceV2 @query)
    if ($rows.Count -ge $maxRows) {
        Write-Warning "$($day.ToString('yyyy-MM-dd')) reached $maxRows rows, so its count is incomplete. Use -RecipientAddress to narrow the search."
    }
    foreach ($row in $rows) {
        # The key removes rows that two neighbouring days both return.
        $failures["$($row.MessageTraceId)|$($row.RecipientAddress)"] = $row
    }
}

$ordered = @($failures.Values | Sort-Object Received -Descending)
Write-Host "Failed messages found: $($ordered.Count)"
if ($ordered.Count -gt $MaxLookups) {
    Write-Warning "Only the newest $MaxLookups are looked up. Raise -MaxLookups to check the rest."
}
$toCheck  = [math]::Min($ordered.Count, $MaxLookups)
$slowDown = $toCheck -gt 80

$position = 0
$checked = foreach ($row in $ordered) {
    $position++
    $reason = ''
    if ($position -gt $MaxLookups) {
        $group = 'NotChecked'
    } else {
        Write-Progress -Activity 'Looking up failed messages' -Status "$position of $toCheck" -PercentComplete (100 * $position / $toCheck)
        try {
            $events = @(Get-MessageTraceDetailV2 -MessageTraceId $row.MessageTraceId -RecipientAddress $row.RecipientAddress `
                    -StartDate $firstDay.ToLocalTime() -EndDate $now.ToLocalTime() -ErrorAction Stop)
            $reason = ($events | ForEach-Object { "$($_.Detail)" }) -join ' '
            $group = if (-not $reason.Trim())            { 'LookupFailed' }
                     elseif ($reason -match '5\.7\.236') { 'Limit' }
                     elseif ($reason -match 'RESOLVER\.OOF') { 'AutomaticReply' }
                     else                                { 'Other' }
        } catch {
            $group  = 'LookupFailed'
            $reason = $_.Exception.Message
        }
        if ($slowDown) { Start-Sleep -Milliseconds 3200 }
    }
    [PSCustomObject]@{
        ReceivedUtc = $row.Received
        Group       = $group
        Sender      = $row.SenderAddress
        Recipient   = $row.RecipientAddress
        Reason      = $reason
    }
}
$checked = @($checked)
Write-Progress -Activity 'Looking up failed messages' -Completed

$unknown = @($checked | Where-Object Group -in 'LookupFailed', 'NotChecked').Count
if ($unknown -gt 0) {
    Write-Warning "$unknown failures have no known reason, so the Limit count may be too low."
}

if ($Detailed) {
    $checked
} else {
    for ($day = $firstDay; $day -lt $now; $day = $day.AddDays(1)) {
        $today = @($checked | Where-Object { ([datetime]$_.ReceivedUtc).Date -eq $day.Date })
        [PSCustomObject]@{
            DayUtc         = $day.ToString('yyyy-MM-dd')
            Failed         = $today.Count
            Limit          = @($today | Where-Object Group -eq 'Limit').Count
            AutomaticReply = @($today | Where-Object Group -eq 'AutomaticReply').Count
            Other          = @($today | Where-Object Group -eq 'Other').Count
            LookupFailed   = @($today | Where-Object Group -eq 'LookupFailed').Count
            NotChecked     = @($today | Where-Object Group -eq 'NotChecked').Count
        }
    }
}
