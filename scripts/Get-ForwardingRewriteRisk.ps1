<#
.SYNOPSIS
    Lists mailboxes that forward to external addresses, and shows how much room
    each one leaves before Exchange Online falls back to the default domain when
    it rewrites the envelope sender. Read-only.

.DESCRIPTION
    When Exchange Online forwards a message to an external address, the Sender
    Rewriting Scheme (SRS) builds a new envelope sender in this form:

      <mailbox>+SRS=<hash>=<timestamp>=<sender domain>=<sender name>@<mailbox domain>

    If the part before the @ would be longer than 64 characters, it uses this
    form instead:

      bounces+SRS=<hash>=<timestamp>@<default accepted domain>

    If the default domain is an onmicrosoft.com domain, every message in the
    second form counts toward the limit of 100 external recipients in 24 hours.

    The script needs an open Exchange Online PowerShell session. It reads the
    accepted domains and the mailboxes with ForwardingSmtpAddress set, and works
    out RoomForSender: the longest sender address, without the @, that still fits.

    The fixed parts of the first form take 15 characters. That figure assumes a
    hash of 5 characters and a timestamp of 2, as in the example on Microsoft
    Learn, so treat a result within a few characters of the limit as uncertain.

    Not covered: Inbox rules, mail flow rules and groups with external members.
    Mailboxes that forward to a recipient object (ForwardingAddress) are counted,
    not analysed. Written for the worldwide commercial cloud.

.PARAMETER EnvelopeSender
    Optional. An envelope sender (MAIL FROM, Return-Path) to test against every
    mailbox. Take it from the Return-Path header of a real message, because it is
    often much longer than the From address. Leave out the angle brackets.

.EXAMPLE
    .\Get-ForwardingRewriteRisk.ps1 | Format-Table -AutoSize

.EXAMPLE
    .\Get-ForwardingRewriteRisk.ps1 -EnvelopeSender 'name@fabrikam.com' | Format-Table -AutoSize
#>
[CmdletBinding()]
param(
    [ValidatePattern('^[^@\s<>]+@[^@\s<>]+$')][string]$EnvelopeSender
)

$maxLocalPart = 64   # documented limit for the part before the @
$fixedParts   = 15   # "+SRS=" 5, hash 5, "=" 1, timestamp 2, "=" 1, "=" 1

if (-not (Get-Command Get-AcceptedDomain -ErrorAction SilentlyContinue)) {
    throw 'Get-AcceptedDomain is not available. Run Connect-ExchangeOnline first, with an account that can read accepted domains.'
}

$accepted      = @(Get-AcceptedDomain -ErrorAction Stop)
$acceptedNames = @($accepted | ForEach-Object { "$($_.DomainName)" })
$defaultDomain = "$(($accepted | Where-Object Default | Select-Object -First 1).DomainName)"
$defaultIsInitial = $defaultDomain -like '*.onmicrosoft.com'

Write-Host "Default domain: $defaultDomain"
if ($defaultIsInitial) {
    Write-Host 'This is an onmicrosoft.com domain, so forwards that fall back count toward the limit.' -ForegroundColor Yellow
} else {
    Write-Host 'This is a custom domain, so forwards that fall back do not use onmicrosoft.com.' -ForegroundColor Green
}

$byObject = @(Get-EXOMailbox -ResultSize Unlimited -Filter 'ForwardingAddress -ne $null' -ErrorAction Stop)
if ($byObject.Count -gt 0) {
    Write-Host "Mailboxes that forward to a recipient object, to check by hand: $($byObject.Count)"
}

$forwarding = @(Get-EXOMailbox -ResultSize Unlimited -Filter 'ForwardingSmtpAddress -ne $null' `
        -Properties ForwardingSmtpAddress, DeliverToMailboxAndForward -ErrorAction Stop)

$results = foreach ($mailbox in $forwarding) {
    $target       = "$($mailbox.ForwardingSmtpAddress)" -replace '^smtp:', ''
    $targetDomain = ($target -split '@')[-1]
    if ($acceptedNames -contains $targetDomain) { continue }

    $localPart, $mailboxDomain = "$($mailbox.PrimarySmtpAddress)" -split '@', 2
    $room = $maxLocalPart - $fixedParts - $localPart.Length

    $row = [ordered]@{
        Mailbox       = "$($mailbox.PrimarySmtpAddress)"
        ForwardsTo    = $target
        KeepsCopy     = [bool]$mailbox.DeliverToMailboxAndForward
        RoomForSender = $room
    }

    if ($EnvelopeSender) {
        $senderDomain = ($EnvelopeSender -split '@')[-1]
        $senderLength = $EnvelopeSender.Length - 1
        if ($acceptedNames -contains $senderDomain) {
            $expected = 'Not rewritten (accepted domain, observed behaviour)'
            $usesInitial = $senderDomain -like '*.onmicrosoft.com'
        } elseif ($senderLength -le $room) {
            $expected = "$localPart+SRS=...@$mailboxDomain"
            $usesInitial = $mailboxDomain -like '*.onmicrosoft.com'
        } else {
            $expected = "bounces+SRS=...@$defaultDomain"
            $usesInitial = $defaultIsInitial
        }
        $row.CountsTowardLimit = $usesInitial
        $row.ExpectedSender    = $expected
    }
    [PSCustomObject]$row
}

Write-Host "Mailboxes that forward to an external address: $(@($results).Count)"
$results | Sort-Object RoomForSender, Mailbox
