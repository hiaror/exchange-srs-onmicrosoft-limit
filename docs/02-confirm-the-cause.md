# Confirm the Cause

The script in Step 2 of the README gives a prediction. This page explains how to check it on a real message.

## Find the envelope sender of the original message

Open a message in the forwarding mailbox and view its headers. If the mailbox does not keep a copy, use a copy of the same kind of message that was delivered somewhere else. The `Return-Path` header holds the envelope sender:

```
Return-Path: name=example.com__0abc1234567890def@abc123.bnc.salesforce.com
From: name@example.com
```

The example is invented and follows the format that Salesforce documents. The From address has 15 characters without the @, and the envelope sender has 60. That is too long for any mailbox name.

## Read the extended message trace report

The envelope sender of the forward is in the extended report, but not in the quick results of a message trace.

1. In the Exchange admin center, go to **Mail flow**, then **Message trace**, and start a new trace.
2. Enter the external address that receives the forwards as the recipient. Leave the sender empty, or use the original sender. In the validated run, `sender_address` stayed the original sender, not the forwarding mailbox.
3. Choose **Extended report** and submit it. Microsoft notes that the report can take several hours, and that the last 24 hours are not typically available.
4. Open the CSV file and look at the rows for the external recipient.

| Column | Rewritten to the default domain | Rewritten, on the mailbox domain | Not rewritten |
| --- | --- | --- | --- |
| `return_path` | `bounces+SRS=...@yourtenant.onmicrosoft.com` | `support+SRS=...@yourdomain.com` | The original envelope sender |
| `custom_data` | `SenderRewritten=True` on the `AGENTINFO` row | No example was captured | No `SenderRewritten` |

Look at the domain in `return_path`. If it is one of your onmicrosoft.com domains, the message counts toward the limit. A trace has several rows for each message, so look at all of them.

Microsoft documents `return_path` as the address given in MAIL FROM. The `SenderRewritten` value was observed in the validated run, and no documentation was found for it.

## Find what else sends from onmicrosoft.com

Forwards may not be the only traffic that counts. The Change Optics Report in the Exchange admin center, under **Reports**, then **Mail flow**, has a scenario for mail sent from onmicrosoft.com. It shows example messages rather than every message, so it helps to find sources, but it does not give a count. The Exchange Team Blog post about the limit lists other sources, such as Bookings invitations and meeting forward notifications.

## References

- [Message trace in the Exchange admin center](https://learn.microsoft.com/en-us/exchange/monitoring/trace-an-email-message/message-trace-modern-eac)
- [Get-MessageTraceV2](https://learn.microsoft.com/en-us/powershell/module/exchangepowershell/get-messagetracev2)
- [Get-MessageTraceDetailV2](https://learn.microsoft.com/en-us/powershell/module/exchangepowershell/get-messagetracedetailv2)
- [Limiting Onmicrosoft Domain Usage for Sending Emails (Exchange Team Blog)](https://techcommunity.microsoft.com/blog/exchange/limiting-onmicrosoft-domain-usage-for-sending-emails/4446167)
- [The Change Optics Report is now Generally Available (Exchange Team Blog)](https://techcommunity.microsoft.com/blog/exchange/the-change-optics-report-is-now-generally-available-in-exchange-online/4565858)
