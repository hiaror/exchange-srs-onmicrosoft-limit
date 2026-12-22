# Exchange Online: Finding Forwards Rewritten to onmicrosoft.com with PowerShell, and Fixing 550 5.7.236

## Overview

Mailboxes that forward to an external address can start failing with `550 5.7.236`, even when nobody in the organisation sends mail from an onmicrosoft.com address. The error says that the tenant has exceeded its daily limit for external email from its onmicrosoft.com domains, which makes little sense when every mailbox has a custom domain.

The cause is a combination of two documented behaviours. When Exchange Online forwards a message, it rewrites the envelope sender, and when the rewritten address would be too long it falls back to an address on the default domain of the tenant. If that default domain is still the initial onmicrosoft.com domain, each of those forwards counts toward a limit of 100 external recipients in 24 hours for the whole tenant.

This repository explains how to confirm that this is what is happening, using Exchange Online PowerShell and message trace, and describes two ways to fix it. The cause and one of the two fixes were confirmed on a real tenant in December 2026. No output or logs from that tenant are published here, and the sample output below comes from running the scripts on invented data. Example addresses are placeholders: `yourdomain.com` stands for a custom domain, `yourtenant.onmicrosoft.com` for the initial domain, and `fabrikam.com` and `example.com` for outside senders.

## Why This Exists

I support a Microsoft 365 tenant where shared mailboxes forward customer emails to Salesforce, and one day some of those forwards started to fail with 550 5.7.236. The error said that we had sent too much external email from our onmicrosoft.com domain, which was confusing because the messages that failed came from senders on other domains.

The answer was in the extended message trace report. The return path of the failed forwards was an address on our onmicrosoft.com domain that nobody had created. Exchange Online had written it while forwarding the message. From there I had to put the explanation together from separate Microsoft pages and a Salesforce help article, so I have collected it here in the order I would have liked to find it.

## Who This Is For

Microsoft 365 and Exchange Online administrators whose forwarded mail fails with `550 5.7.236`, or who have mailboxes that forward to a ticketing system, a CRM or another outside service and want to know whether they are close to the limit.

## What This Covers

- How Exchange Online rewrites the envelope sender of a forward, and when it falls back to the default domain
- Checking the default domain and the mailboxes that forward with `ForwardingSmtpAddress`, with a read-only script
- Confirming the rewrite on a real message, from its headers or an extended message trace report
- Counting the failures caused by the limit, by day, with a read-only script
- Fix A: a managed custom domain as the default domain, which is the route Microsoft recommends
- Fix B: shortening the envelope sender in the sending system, with Salesforce as the worked example
- Known issues I met while finding the cause and testing the scripts

## Repository Structure

```
exchange-srs-onmicrosoft-limit/
├── docs/
│   ├── 01-why-it-happens.md          The rewrite, the 64 character rule and the limit
│   ├── 02-confirm-the-cause.md       Read the headers and the extended trace report
│   ├── 03-fix-the-default-domain.md  Fix A, and which domains can be the default
│   └── 04-fix-the-sending-system.md  Fix B, with Salesforce as the example
├── scripts/
│   ├── Get-ForwardingRewriteRisk.ps1     Lists external forwards and the room each one leaves
│   └── Get-OnmicrosoftLimitFailure.ps1   Counts failures on the limit, by day
├── .gitignore
├── LICENSE
└── README.md
```

## Prerequisites

- The Exchange Online PowerShell module, version 3.7.0 or later, which `Get-MessageTraceV2` needs. Install it with `Install-Module ExchangeOnlineManagement -Scope CurrentUser`.
- An account that can read mailboxes, accepted domains, mail flow rules and message trace. The Exchange Administrator role covers all of it. For read-only access, Microsoft [lists the matching roles](https://learn.microsoft.com/en-us/exchange/permissions-exo/permissions-exo) in the View-Only Organization Management role group, which was not tested here. Neither script changes anything.
- For Fix A, the Domain Name Administrator role and a verified custom domain that is managed. Microsoft [does not allow a federated domain to be the default](https://learn.microsoft.com/en-us/entra/identity/users/domains-manage#set-the-primary-domain-name-for-your-microsoft-entra-organization). The check in doc 03 uses the Microsoft Graph PowerShell SDK.
- For Fix B, an administrator of the system that sends the mail.

## Step 1: Check the Default Domain and the Forwards

```powershell
Connect-ExchangeOnline
Get-AcceptedDomain | Format-Table DomainName, DomainType, Default -AutoSize
```

If the domain marked as default ends in `onmicrosoft.com`, forwards that fall back count toward the limit. Then list the mailboxes that forward to external addresses with [Get-ForwardingRewriteRisk.ps1](scripts/Get-ForwardingRewriteRisk.ps1):

```powershell
.\scripts\Get-ForwardingRewriteRisk.ps1 | Format-Table -AutoSize
```

Output from sample data:

```
Default domain: yourtenant.onmicrosoft.com
This is an onmicrosoft.com domain, so forwards that fall back count toward the limit.
Mailboxes that forward to an external address: 2

Mailbox                          ForwardsTo        KeepsCopy RoomForSender
-------                          ----------        --------- -------------
customer.feedback@yourdomain.com cases@example.com     False            32
support@yourdomain.com           cases@example.com      True            42
```

`RoomForSender` is the longest sender address, not counting the @, that still fits before the fallback. The figure depends only on the length of the mailbox name, so long mailbox names leave the least room.

The script reads `ForwardingSmtpAddress` only. It counts mailboxes that forward to a recipient object, and it does not read Inbox rules, mail flow rules or groups with external members, so a result of 0 does not mean that nothing is forwarded. List the mail flow rules that redirect with this command:

```powershell
Get-TransportRule -ResultSize Unlimited | Where-Object RedirectMessageTo | Format-Table Name, State, RedirectMessageTo -AutoSize
```

A rule that redirects to an external address always uses the default domain, whatever the length. See [docs/01-why-it-happens.md](docs/01-why-it-happens.md).

## Step 2: Confirm the Rewrite on a Real Message

Take the envelope sender of a message that arrives in one of those mailboxes. It is the `Return-Path` header, and it is often much longer than the From address. Leave out the angle brackets. Test it against the mailboxes from Step 1:

```powershell
.\scripts\Get-ForwardingRewriteRisk.ps1 -EnvelopeSender 'name@fabrikam.com' | Format-Table -AutoSize
```

Output from sample data, for a long bounce address of 60 characters without the @:

```
Mailbox                          ForwardsTo        KeepsCopy RoomForSender CountsTowardLimit ExpectedSender
-------                          ----------        --------- ------------- ----------------- --------------
customer.feedback@yourdomain.com cases@example.com     False            32              True bounces+SRS=...@yourtenant.onmicrosoft.com
support@yourdomain.com           cases@example.com      True            42              True bounces+SRS=...@yourtenant.onmicrosoft.com
```

A `CountsTowardLimit` of `True` is a prediction. To check it on a real message, read the `return_path` column of an extended message trace report, as described in [docs/02-confirm-the-cause.md](docs/02-confirm-the-cause.md).

## Step 3: Count the Failures

Count the failed messages by day with [Get-OnmicrosoftLimitFailure.ps1](scripts/Get-OnmicrosoftLimitFailure.ps1):

```powershell
.\scripts\Get-OnmicrosoftLimitFailure.ps1 -Days 3 | Format-Table -AutoSize
```

Output from sample data, with a fix made on the second day:

```
Failed messages found: 92

DayUtc     Failed Limit AutomaticReply Other LookupFailed NotChecked
------     ------ ----- -------------- ----- ------------ ----------
2026-11-16     47    42              5     0            0          0
2026-11-17     42    37              4     1            0          0
2026-11-18      3     0              3     0            0          0
```

`Limit` is the number of messages that failed with `5.7.236`. Read it together with `LookupFailed` and `NotChecked`, because the real number can be higher than `Limit` shows while either of those is above 0. In a busy tenant, use `-RecipientAddress` to read only the addresses that receive the forwards.

## Step 4: Choose a Fix

| | Fix A: default domain | Fix B: sending system |
| --- | --- | --- |
| What changes | The tenant default domain becomes a managed custom domain | The sending system uses a shorter envelope sender, or one on your own domain |
| What it covers | Every forward that falls back, from any sender | Only the mail from that system |
| Who makes the change | Microsoft 365 administrator | Administrator of the sending system |
| When it is not possible | No verified custom domain is managed, or the organisation keeps its current default | The sender is outside your control |
| Status here | Documented by Microsoft, not tested here | Validated in this run |

Start with Fix A if you can. It removes the cause for every sender, and it follows Microsoft's advice. Fix B is the route when the default domain cannot change, which was the case in the validated run.

- [docs/03-fix-the-default-domain.md](docs/03-fix-the-default-domain.md)
- [docs/04-fix-the-sending-system.md](docs/04-fix-the-sending-system.md)

## Step 5: Verify

The limit uses a rolling window of 24 hours, so messages rewritten before the change keep counting for a day after it. Judge the result from the second day, and over at least one normal working day:

```powershell
.\scripts\Get-OnmicrosoftLimitFailure.ps1 -Days 3 | Format-Table -AutoSize
```

Then repeat the check in Step 2 on a new message. The `return_path` of the forward should no longer be on your onmicrosoft.com domain.

## Validated Environment

| Component | Detail |
| --- | --- |
| Cloud | Microsoft 365 worldwide commercial cloud |
| Default domain | The initial onmicrosoft.com domain |
| Forwarding | Mailbox forwarding (`ForwardingSmtpAddress`) to Salesforce Email-to-Case addresses |
| Sending system | Salesforce, with **Activate bounce management** and **Enable compliance with standard email security mechanisms** both on before the fix |
| Fix used | Fix B |
| Scripts | PowerShell 7.7.1 with ExchangeOnlineManagement 3.9.2 on Windows 11 Pro, run read-only on a separate tenant |
| Date | December 2026 |

The separate tenant had no external forwards, no mail flow rules and no failed messages in the 10 days before the test. Those runs confirmed that the commands work, but there was no data to test the predictions and counts against. An earlier script counted the real failures in the validated run.

## Result

After the two Salesforce settings were turned off, forwards of that mail kept their original envelope sender and none of them failed on the limit in the four full days that were checked, two of which were working days. The other forwards in the tenant stopped failing on the limit as well. My reading is that the Salesforce mail had used up most of the limit.

## Known Issues

- **Results on the day of the change.** When I checked a few hours after the Salesforce settings were turned off, the only failures left were automatic replies. That looked good, but on the day before the change the failures had also started only in the early afternoon, once enough forwards had been sent to reach the limit. I waited for a full 24 hours before I told anyone it was fixed, and then checked four full days.
- **Automatic replies in the failed list.** After the fix there were still failed messages in the trace, and all of them were internal out of office replies with `RESOLVER.OOF.IntToExt`. Microsoft describes [this entry](https://learn.microsoft.com/en-us/troubleshoot/exchange/email-delivery/understand-troubleshoot-oof-replies) as normal, and it has nothing to do with the limit.
- **Lookups that stopped working during a long run.** On one run, my earlier script could not read the details of some failed messages, and the summary showed 0 failures on the limit for a day when the reasons were in fact unknown. The script in this repository shows those messages as `LookupFailed`, so that they are not missed.
- **The sender in the extended report.** I expected to see the forwarding mailbox as the sender, but `sender_address` still showed the original sender. The rewritten address was in `return_path`.
- **Sign-in error when testing the scripts.** `Connect-ExchangeOnline` stopped with `A window handle must be configured` because it ran in a process without its own window. Adding `-DisableWAM` in a new PowerShell process moved the sign-in to the browser, and it worked.

## Safety Notes

- Both scripts are read-only. They change no mailbox, domain or mail flow setting.
- With `-Detailed`, the second script returns the addresses of senders and recipients. Treat that output as personal data, and do not commit it to a repository.
- Changing the default domain affects the addresses of accounts created later. Tell the people who create accounts before you change it.
- Before you shorten the envelope sender of a system that sends as your domain, make sure that the SPF record of that domain includes the system. A DKIM signature for the domain is worth having as well. Without them, receiving systems can reject its mail or treat it as spam.

## Disclaimer

Provided as-is for reference and learning purposes. Test the approach in a non-production environment before applying it to one that matters. Microsoft 365 and Salesforce behaviour can change, so confirm the current guidance in the vendor documentation.

## Blog Post

A full write-up of how I found the cause, the Salesforce settings behind it, and how I checked the result is at [AroraMSP: Forwarded email failing with 550 5.7.236, and why it counted against our onmicrosoft.com limit](https://aroramsp.com/blog/exchange-srs-onmicrosoft-limit/).
